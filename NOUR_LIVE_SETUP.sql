-- NOUR LIVE — invitations sécurisées et sessions vidéo intégrées Digital Samba
-- À exécuter dans Supabase SQL Editor après les migrations existantes.
create extension if not exists pgcrypto;
create table if not exists public.ns_live_sessions (
 id uuid primary key default gen_random_uuid(),
 teacher_id uuid not null references auth.users(id) on delete cascade,
 room_name text not null unique,
 started_at timestamptz not null default now(),
 late_until timestamptz not null default (now()+interval '10 minutes'),
 status text not null default 'active' check(status in ('active','ended')),
 ended_at timestamptz,
 created_at timestamptz not null default now()
);
create table if not exists public.ns_live_session_students (
 session_id uuid not null references public.ns_live_sessions(id) on delete cascade,
 student_id uuid not null references public.students(id) on delete cascade,
 first_joined_at timestamptz,
 primary key(session_id,student_id)
);
create index if not exists ns_live_sessions_teacher_status_idx on public.ns_live_sessions(teacher_id,status,started_at desc);
alter table public.ns_live_session_students add column if not exists first_joined_at timestamptz;
create index if not exists ns_live_participants_student_idx on public.ns_live_session_students(student_id,session_id);
alter table public.ns_live_sessions enable row level security;
alter table public.ns_live_session_students enable row level security;
revoke all on public.ns_live_sessions from anon,authenticated;
revoke all on public.ns_live_session_students from anon,authenticated;

create or replace function public.ns_teacher_start_live_session(p_student_ids uuid[])
returns jsonb language plpgsql security definer set search_path=public,extensions
as $$
declare sid uuid; room text; n integer;
begin
 if auth.uid() is null or not exists(select 1 from public.profiles where user_id=auth.uid() and role='teacher') then raise exception 'Accès réservé à la professeure.'; end if;
 if p_student_ids is null or cardinality(p_student_ids)<1 or cardinality(p_student_ids)>20 then raise exception 'Sélectionne entre 1 et 20 élèves.'; end if;
 select count(distinct s.id) into n from public.students s where s.id=any(p_student_ids) and s.created_by=auth.uid();
 if n<>cardinality(p_student_ids) then raise exception 'Un élève sélectionné est introuvable.'; end if;
 if exists(select 1 from public.ns_live_sessions where teacher_id=auth.uid() and status='active') then raise exception 'Une visioconférence est déjà active. Termine-la avant d’en lancer une autre.'; end if;
 room := 'ns-' || encode(extensions.gen_random_bytes(20),'hex');
 insert into public.ns_live_sessions(teacher_id,room_name,started_at,late_until,status)
 values(auth.uid(),room,now(),now()+interval '10 minutes','active') returning id into sid;
 insert into public.ns_live_session_students(session_id,student_id) select sid,student_id from unnest(p_student_ids) as u(student_id);
 return jsonb_build_object('ok',true,'session_id',sid,'started_at',now(),'late_until',now()+interval '10 minutes');
end; $$;

create or replace function public.ns_teacher_live_room(p_session_id uuid)
returns jsonb language plpgsql security definer set search_path=public
as $$
declare result jsonb;
begin
 select jsonb_build_object('ok',true,'session_id',id,'room_name',room_name,'status',status) into result
 from public.ns_live_sessions where id=p_session_id and teacher_id=auth.uid() and status='active'
 and exists(select 1 from public.profiles where user_id=auth.uid() and role='teacher');
 return coalesce(result,jsonb_build_object('ok',false,'message','Séance introuvable ou terminée.'));
end; $$;

create or replace function public.ns_student_live_invitation(p_student_id uuid,p_upload_token text)
returns jsonb language plpgsql security definer set search_path=public
as $$
declare result jsonb;
begin
 if not exists(select 1 from public.students where id=p_student_id and upload_token=p_upload_token) then return jsonb_build_object('ok',false,'message','Accès élève invalide.'); end if;
 select jsonb_build_object('ok',true,'session_id',v.id,'room_name',v.room_name,'student_name',s.child_name,'started_at',v.started_at,'late_until',v.late_until,
 'status',case when v.status='ended' then 'ended' when now()>v.late_until and p.first_joined_at is null then 'expired' else 'active' end)
 into result from public.ns_live_sessions v join public.ns_live_session_students p on p.session_id=v.id
 join public.students s on s.id=p.student_id
 where p.student_id=p_student_id order by v.started_at desc limit 1;
 return coalesce(result,jsonb_build_object('ok',true,'status','none'));
end; $$;

create or replace function public.ns_student_live_join(p_session_id uuid,p_student_id uuid,p_upload_token text)
returns jsonb language plpgsql security definer set search_path=public
as $$
declare result jsonb;
begin
 if not exists(select 1 from public.students where id=p_student_id and upload_token=p_upload_token) then
  return jsonb_build_object('ok',false,'message','Accès élève invalide.');
 end if;
 update public.ns_live_session_students p
 set first_joined_at=coalesce(p.first_joined_at,now())
 from public.ns_live_sessions v
 where p.session_id=p_session_id and p.student_id=p_student_id and v.id=p.session_id
 and v.status='active' and (p.first_joined_at is not null or now()<=v.late_until);
 if not found then return jsonb_build_object('ok',false,'message','Le délai de 10 minutes est dépassé ou la séance est terminée.'); end if;
 select jsonb_build_object('ok',true,'session_id',v.id,'room_name',v.room_name,'student_name',s.child_name)
 into result from public.ns_live_sessions v
 join public.ns_live_session_students p on p.session_id=v.id and p.student_id=p_student_id
 join public.students s on s.id=p.student_id
 where v.id=p_session_id and v.status='active';
 return coalesce(result,jsonb_build_object('ok',false,'message','Séance introuvable.'));
end; $$;

create or replace function public.ns_teacher_end_live_session(p_session_id uuid)
returns jsonb language plpgsql security definer set search_path=public
as $$
declare changed integer;
begin
 update public.ns_live_sessions set status='ended',ended_at=now()
 where id=p_session_id and teacher_id=auth.uid() and status='active'
 and exists(select 1 from public.profiles where user_id=auth.uid() and role='teacher');
 get diagnostics changed=row_count;
 if changed=0 then return jsonb_build_object('ok',false,'message','Séance introuvable ou déjà terminée.'); end if;
 return jsonb_build_object('ok',true);
end; $$;

revoke all on function public.ns_teacher_start_live_session(uuid[]) from public,anon;
revoke all on function public.ns_teacher_live_room(uuid) from public,anon;
revoke all on function public.ns_student_live_invitation(uuid,text) from public;
revoke all on function public.ns_teacher_end_live_session(uuid) from public,anon;
revoke all on function public.ns_student_live_join(uuid,uuid,text) from public;
grant execute on function public.ns_teacher_start_live_session(uuid[]) to authenticated;
grant execute on function public.ns_teacher_live_room(uuid) to authenticated;
grant execute on function public.ns_student_live_invitation(uuid,text) to anon,authenticated;
grant execute on function public.ns_teacher_end_live_session(uuid) to authenticated;
grant execute on function public.ns_student_live_join(uuid,uuid,text) to anon,authenticated;

-- Rafraîchir le cache des fonctions RPC de Supabase/PostgREST.
notify pgrst, 'reload schema';
