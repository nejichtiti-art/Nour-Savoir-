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
