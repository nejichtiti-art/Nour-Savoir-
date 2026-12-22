-- NOUR & SAVOIR — accès séparé du gestionnaire financier
-- À exécuter dans Supabase > SQL Editor.
create table if not exists public.finance_access (
  user_id uuid primary key references auth.users(id) on delete cascade,
  pin_hash text not null,
  failed_attempts integer not null default 0,
  locked_until timestamptz,
  updated_at timestamptz not null default now()
);
alter table public.finance_access enable row level security;
revoke all on public.finance_access from anon, authenticated;

create or replace function public.set_finance_access_pin(p_pin text)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
begin
  if auth.uid() is null or not exists (
    select 1 from public.profiles
    where user_id = auth.uid() and role = 'teacher'
  ) then
    raise exception 'Seule la professeure peut créer l’accès gestionnaire.';
  end if;
  if p_pin is null or length(p_pin) < 8 or length(p_pin) > 64 then
    raise exception 'Le code doit contenir entre 8 et 64 caractères.';
  end if;
  insert into public.finance_access(user_id, pin_hash, failed_attempts, locked_until, updated_at)
  values(auth.uid(), crypt(p_pin, gen_salt('bf')), 0, null, now())
  on conflict(user_id) do update
    set pin_hash = excluded.pin_hash,
        failed_attempts = 0,
        locked_until = null,
        updated_at = now();
  return jsonb_build_object('ok', true);
end;
$$;

create or replace function public.verify_finance_access(p_email text, p_pin text)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_user_id uuid;
  v_hash text;
  v_attempts integer;
  v_locked timestamptz;
begin
  if p_email is null or p_pin is null or length(p_pin) > 64 then
    return jsonb_build_object('ok', false, 'message', 'Identifiants incorrects.');
  end if;

  select u.id into v_user_id
  from auth.users u
  join public.profiles p on p.user_id = u.id
  where lower(u.email) = lower(trim(p_email))
    and p.role = 'teacher'
  limit 1;

  if v_user_id is null then
    return jsonb_build_object('ok', false, 'message', 'Identifiants incorrects.');
  end if;

  select pin_hash, failed_attempts, locked_until
    into v_hash, v_attempts, v_locked
  from public.finance_access
  where user_id = v_user_id;

  if v_hash is null then
    return jsonb_build_object('ok', false, 'message', 'Accès gestionnaire non configuré.');
  end if;
  if v_locked is not null and v_locked > now() then
    return jsonb_build_object('ok', false, 'message', 'Trop de tentatives. Réessaie dans 15 minutes.');
  end if;

  if crypt(p_pin, v_hash) = v_hash then
    update public.finance_access
      set failed_attempts = 0, locked_until = null
      where user_id = v_user_id;
    return jsonb_build_object('ok', true);
  end if;

  update public.finance_access
    set failed_attempts = case when locked_until is not null and locked_until <= now() then 1 else failed_attempts + 1 end,
        locked_until = case
          when (case when locked_until is not null and locked_until <= now() then 1 else failed_attempts + 1 end) >= 5
          then now() + interval '15 minutes'
          else null
        end
    where user_id = v_user_id;

  return jsonb_build_object('ok', false, 'message', 'Identifiants incorrects.');
end;
$$;

revoke all on function public.set_finance_access_pin(text) from public, anon;
grant execute on function public.set_finance_access_pin(text) to authenticated;
revoke all on function public.verify_finance_access(text,text) from public;
grant execute on function public.verify_finance_access(text,text) to anon, authenticated;


-- NOUR & SAVOIR — registre financier réel (recettes/dépenses saisies)
create table if not exists public.finance_transactions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  kind text not null check (kind in ('income','expense')),
  status text not null default 'paid' check (status in ('paid','pending')),
  label text not null check (length(trim(label)) between 2 and 120),
  category text not null default 'Autre' check (length(trim(category)) between 1 and 60),
  amount numeric(12,2) not null check (amount > 0),
  transaction_date date not null default current_date,
  note text,
  created_at timestamptz not null default now(),
  check (kind = 'income' or status = 'paid')
);
create index if not exists finance_transactions_user_date_idx
  on public.finance_transactions(user_id, transaction_date desc);
alter table public.finance_transactions enable row level security;
revoke all on public.finance_transactions from anon, authenticated;

-- Vérifie le code gestionnaire et applique le verrouillage après 5 erreurs.
create or replace function public.ns_finance_authorize(p_email text, p_pin text)
returns uuid
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_user_id uuid;
  v_hash text;
  v_attempts integer;
  v_locked timestamptz;
  v_next integer;
begin
  if p_email is null or p_pin is null or length(p_pin) > 64 then
    return null;
  end if;
  select u.id into v_user_id
  from auth.users u
  join public.profiles p on p.user_id = u.id
  where lower(u.email) = lower(trim(p_email)) and p.role = 'teacher'
  limit 1;
  if v_user_id is null then return null; end if;

  select pin_hash, failed_attempts, locked_until
    into v_hash, v_attempts, v_locked
  from public.finance_access where user_id = v_user_id
  for update;
  if v_hash is null then return null; end if;
  if v_locked is not null and v_locked > now() then return null; end if;

  if crypt(p_pin, v_hash) = v_hash then
    update public.finance_access set failed_attempts=0, locked_until=null
      where user_id=v_user_id;
    return v_user_id;
  end if;

  v_next := case when v_locked is not null and v_locked <= now() then 1 else coalesce(v_attempts,0)+1 end;
  update public.finance_access
    set failed_attempts=v_next,
        locked_until=case when v_next >= 5 then now()+interval '15 minutes' else null end
    where user_id=v_user_id;
  return null;
end;
$$;
revoke all on function public.ns_finance_authorize(text,text) from public, anon, authenticated;

create or replace function public.ns_finance_dashboard(p_email text, p_pin text)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_user_id uuid;
  v_result jsonb;
begin
  v_user_id := public.ns_finance_authorize(p_email,p_pin);
  if v_user_id is null then
    return jsonb_build_object('ok',false,'message','Code incorrect ou accès temporairement bloqué.');
  end if;

  select jsonb_build_object(
    'ok',true,
    'income',coalesce((select sum(amount) from public.finance_transactions where user_id=v_user_id and kind='income' and status='paid'),0),
    'pending',coalesce((select sum(amount) from public.finance_transactions where user_id=v_user_id and kind='income' and status='pending'),0),
    'expenses',coalesce((select sum(amount) from public.finance_transactions where user_id=v_user_id and kind='expense'),0),
    'months',coalesce((
      select jsonb_agg(jsonb_build_object(
        'month',to_char(m.month_start,'Mon'),
        'income',coalesce(t.income,0),
        'expenses',coalesce(t.expenses,0)
      ) order by m.month_start)
      from (select generate_series(date_trunc('month',current_date)-interval '5 months',date_trunc('month',current_date),interval '1 month')::date as month_start) m
      left join (
        select date_trunc('month',transaction_date)::date as month_start,
          sum(amount) filter(where kind='income' and status='paid') as income,
          sum(amount) filter(where kind='expense') as expenses
        from public.finance_transactions
        where user_id=v_user_id and transaction_date >= date_trunc('month',current_date)-interval '5 months'
        group by 1
      ) t using(month_start)
    ),'[]'::jsonb),
    'transactions',coalesce((
      select jsonb_agg(jsonb_build_object(
        'id',id,'kind',kind,'status',status,'label',label,'category',category,
        'amount',amount,'date',transaction_date,'note',note
      ) order by transaction_date desc,created_at desc)
      from (select * from public.finance_transactions where user_id=v_user_id order by transaction_date desc,created_at desc limit 50) recent
    ),'[]'::jsonb)
  ) into v_result;
  return v_result;
end;
$$;
revoke all on function public.ns_finance_dashboard(text,text) from public;
grant execute on function public.ns_finance_dashboard(text,text) to anon, authenticated;

create or replace function public.ns_finance_add_transaction(
  p_email text,p_pin text,p_kind text,p_status text,p_label text,
  p_category text,p_amount numeric,p_date date,p_note text default null
) returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_user_id uuid;
  v_id uuid;
begin
  v_user_id := public.ns_finance_authorize(p_email,p_pin);
  if v_user_id is null then
    return jsonb_build_object('ok',false,'message','Code incorrect ou accès temporairement bloqué.');
  end if;
  if p_kind not in ('income','expense') then
    return jsonb_build_object('ok',false,'message','Type de mouvement invalide.');
  end if;
  if p_status not in ('paid','pending') or (p_kind='expense' and p_status<>'paid') then
    return jsonb_build_object('ok',false,'message','Statut invalide.');
  end if;
  if p_label is null or length(trim(p_label)) not between 2 and 120
     or p_category is null or length(trim(p_category)) not between 1 and 60
     or p_amount is null or p_amount <= 0 or p_amount > 10000000
     or p_date is null or p_date > current_date + 1 then
    return jsonb_build_object('ok',false,'message','Vérifie le libellé, le montant et la date.');
  end if;
  insert into public.finance_transactions(user_id,kind,status,label,category,amount,transaction_date,note)
  values(v_user_id,p_kind,p_status,trim(p_label),trim(p_category),round(p_amount,2),p_date,nullif(trim(coalesce(p_note,'')),''))
  returning id into v_id;
  return jsonb_build_object('ok',true,'id',v_id);
end;
$$;
revoke all on function public.ns_finance_add_transaction(text,text,text,text,text,text,numeric,date,text) from public;
grant execute on function public.ns_finance_add_transaction(text,text,text,text,text,text,numeric,date,text) to anon, authenticated;
