-- NOUR & SAVOIR — planning parent, disponibilités et abonnements
-- Migration additive. À exécuter dans Supabase SQL Editor après SUPABASE_SCHEMA.sql.
create extension if not exists pgcrypto;

alter table public.students add column if not exists upload_token text;
update public.students set upload_token=encode(extensions.gen_random_bytes(24),'hex') where upload_token is null or upload_token='';
alter table public.students alter column upload_token set default encode(extensions.gen_random_bytes(24),'hex');
alter table public.students alter column upload_token set not null;

alter table public.students add column if not exists parent_portal_token text;
update public.students set parent_portal_token=encode(extensions.gen_random_bytes(32),'hex')
where parent_portal_token is null or parent_portal_token='';
alter table public.students alter column parent_portal_token set default encode(extensions.gen_random_bytes(32),'hex');
alter table public.students alter column parent_portal_token set not null;

create table if not exists public.ns_availability (
 id uuid primary key default gen_random_uuid(),
 teacher_id uuid not null references auth.users(id) on delete cascade,
 starts_at timestamptz not null,
 ends_at timestamptz not null,
 track text not null check(track in ('arabe','coran','both')),
 status text not null default 'available' check(status in ('available','booked','blocked')),
 created_at timestamptz not null default now(),
 check(ends_at>starts_at)
);
create index if not exists ns_availability_week_idx on public.ns_availability(starts_at,status);

create table if not exists public.ns_lessons (
 id uuid primary key default gen_random_uuid(),
 slot_id uuid unique references public.ns_availability(id) on delete set null,
 teacher_id uuid not null references auth.users(id) on delete cascade,
 student_id uuid not null references public.students(id) on delete cascade,
 title text not null default 'Cours',
 starts_at timestamptz not null,
 ends_at timestamptz not null,
 status text not null default 'confirmed' check(status in ('confirmed','completed','cancelled','pending')),
 created_at timestamptz not null default now(),
 check(ends_at>starts_at)
);
create index if not exists ns_lessons_student_date_idx on public.ns_lessons(student_id,starts_at desc);

create table if not exists public.ns_subscriptions (
 id uuid primary key default gen_random_uuid(),
 student_id uuid not null references public.students(id) on delete cascade,
 plan_name text not null,
 frequency text not null default '',
 status text not null default 'active' check(status in ('active','paused','ended')),
 credits_remaining integer check(credits_remaining is null or credits_remaining>=0),
 renews_at timestamptz,
 updated_at timestamptz not null default now(),
 unique(student_id)
);

alter table public.ns_availability enable row level security;
alter table public.ns_lessons enable row level security;
alter table public.ns_subscriptions enable row level security;

drop policy if exists "NS teacher manages availability" on public.ns_availability;
create policy "NS teacher manages availability" on public.ns_availability
for all to authenticated using (
 teacher_id=auth.uid() and exists(select 1 from public.profiles p where p.user_id=auth.uid() and p.role='teacher')
) with check (
 teacher_id=auth.uid() and exists(select 1 from public.profiles p where p.user_id=auth.uid() and p.role='teacher')
);
drop policy if exists "NS teacher manages lessons" on public.ns_lessons;
create policy "NS teacher manages lessons" on public.ns_lessons
for all to authenticated using (
 teacher_id=auth.uid() and exists(select 1 from public.profiles p where p.user_id=auth.uid() and p.role='teacher')
) with check (
 teacher_id=auth.uid() and exists(select 1 from public.profiles p where p.user_id=auth.uid() and p.role='teacher')
);
drop policy if exists "NS teacher manages subscriptions" on public.ns_subscriptions;
create policy "NS teacher manages subscriptions" on public.ns_subscriptions
for all to authenticated using (
 exists(select 1 from public.students s join public.profiles p on p.user_id=auth.uid() and p.role='teacher'
        where s.id=student_id and s.created_by=auth.uid())
) with check (
 exists(select 1 from public.students s join public.profiles p on p.user_id=auth.uid() and p.role='teacher'
        where s.id=student_id and s.created_by=auth.uid())
);

create or replace function public.verify_access_code(p_code text)
returns jsonb language plpgsql security definer set search_path=public,extensions
as $$
declare result jsonb;
begin
 if p_code is null or length(trim(p_code))<10 then return jsonb_build_object('ok',false); end if;
 select jsonb_build_object('ok',true,'role',c.role,'track',s.track,
  'name',case when c.role='student' then s.child_name else s.parent_name end,
  'childName',s.child_name,'student_id',s.id,
  'upload_token',s.upload_token,'parent_portal_token',case when c.role='parent' then s.parent_portal_token else null end)
 into result
 from public.student_access_codes c join public.students s on s.id=c.student_id
 where c.code_hash=encode(digest(upper(trim(p_code)),'sha256'),'hex') and c.revoked_at is null limit 1;
 return coalesce(result,jsonb_build_object('ok',false));
end; $$;
revoke all on function public.verify_access_code(text) from public;
grant execute on function public.verify_access_code(text) to anon,authenticated;

create or replace function public.ns_parent_portal_data(p_student_id uuid,p_parent_token text)
returns jsonb language plpgsql security definer set search_path=public
as $$
declare result jsonb;
begin
 if not exists(select 1 from public.students s where s.id=p_student_id and s.parent_portal_token=p_parent_token) then
  return jsonb_build_object('ok',false,'message','Accès parent invalide. Reconnectez-vous avec votre code parent.');
 end if;
 select jsonb_build_object(
  'ok',true,
  'lessons',coalesce((select jsonb_agg(jsonb_build_object('id',l.id,'title',l.title,'starts_at',l.starts_at,'ends_at',l.ends_at,'status',l.status,
   'status_label',case l.status when 'confirmed' then 'Confirmé' when 'completed' then 'Terminé' when 'cancelled' then 'Annulé' else 'En attente' end)
   order by l.starts_at) from public.ns_lessons l where l.student_id=p_student_id),'[]'::jsonb),
  'available_slots',coalesce((select jsonb_agg(jsonb_build_object('id',a.id,'starts_at',a.starts_at,'ends_at',a.ends_at,'track',a.track)
   order by a.starts_at) from public.ns_availability a join public.students st on st.id=p_student_id
   where a.status='available' and a.starts_at>now() and a.starts_at<now()+interval '14 days'
   and (a.track='both' or a.track=st.track)
   and not exists(select 1 from public.ns_lessons l where l.slot_id=a.id)),'[]'::jsonb),
  'subscription',(select jsonb_build_object('plan_name',sub.plan_name,'frequency',sub.frequency,'status',sub.status,
   'credits_remaining',sub.credits_remaining,'renews_at',sub.renews_at)
   from public.ns_subscriptions sub where sub.student_id=p_student_id limit 1)
 ) into result;
 return result;
end; $$;
revoke all on function public.ns_parent_portal_data(uuid,text) from public;
grant execute on function public.ns_parent_portal_data(uuid,text) to anon,authenticated;

create or replace function public.ns_parent_book_slot(p_student_id uuid,p_parent_token text,p_slot_id uuid)
returns jsonb language plpgsql security definer set search_path=public
as $$
declare st public.students%rowtype; slot public.ns_availability%rowtype;
begin
 select * into st from public.students where id=p_student_id and parent_portal_token=p_parent_token;
 if not found then raise exception 'Accès parent invalide.'; end if;
 select * into slot from public.ns_availability where id=p_slot_id and status='available' for update;
 if not found or slot.starts_at<=now() then raise exception 'Ce créneau n’est plus disponible.'; end if;
 if slot.track not in (st.track,'both') then raise exception 'Ce créneau ne correspond pas au parcours de votre enfant.'; end if;
 update public.ns_availability set status='booked' where id=p_slot_id and status='available';
 if not found then raise exception 'Ce créneau vient d’être réservé.'; end if;
 insert into public.ns_lessons(slot_id,teacher_id,student_id,title,starts_at,ends_at,status)
 values(slot.id,slot.teacher_id,st.id,case when st.track='coran' then 'Cours de Coran' else 'Cours d’arabe' end,
 slot.starts_at,slot.ends_at,'confirmed');
 return jsonb_build_object('ok',true);
end; $$;
revoke all on function public.ns_parent_book_slot(uuid,text,uuid) from public;
grant execute on function public.ns_parent_book_slot(uuid,text,uuid) to anon,authenticated;
