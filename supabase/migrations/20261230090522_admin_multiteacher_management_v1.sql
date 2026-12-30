-- Multi-professor admin management (hosted Supabase migration 20261230090522)
alter table public.profiles
  add column if not exists is_admin boolean not null default false,
  add column if not exists display_name text not null default '',
  add column if not exists status text not null default 'active',
  add column if not exists updated_at timestamptz not null default now();
alter table public.profiles drop constraint if exists profiles_status_check;
alter table public.profiles add constraint profiles_status_check check(status in ('active','suspended'));

-- Preserve the sole existing teacher account and give it an additional admin capability.
do $$
declare n integer; target uuid;
begin
  select count(*) into n from auth.users;
  if n=1 then
    select id into target from auth.users limit 1;
    insert into public.profiles(user_id,role,is_admin,status) values(target,'teacher',true,'active')
    on conflict(user_id) do update set is_admin=true,updated_at=now();
  end if;
end $$;

create or replace function public.ns_active_teacher()
returns boolean language sql stable security invoker set search_path=public
as $$
  select exists(select 1 from public.profiles p where p.user_id=(select auth.uid()) and p.role='teacher' and p.status='active');
$$;
revoke all on function public.ns_active_teacher() from public,anon;
grant execute on function public.ns_active_teacher() to authenticated;

create or replace function public.ns_admin_overview()
returns jsonb language plpgsql security definer set search_path=public,auth,pg_temp
as $$
declare result jsonb;
begin
  if auth.uid() is null or not exists(select 1 from public.profiles p where p.user_id=auth.uid() and (p.is_admin=true or p.role='admin') and p.status='active') then
    raise exception 'Accès réservé à l’administrateur.';
  end if;
  select jsonb_build_object(
    'teachers',coalesce((select jsonb_agg(jsonb_build_object(
      'user_id',p.user_id,'email',u.email,'display_name',p.display_name,'status',p.status,'created_at',p.created_at,
      'students_count',(select count(*) from public.students s where s.created_by=p.user_id),
      'lessons_count',(select count(*) from public.ns_lessons l where l.teacher_id=p.user_id),
      'upcoming_slots_count',(select count(*) from public.ns_availability a where a.teacher_id=p.user_id and a.status='available' and a.starts_at>now())
    ) order by p.created_at) from public.profiles p join auth.users u on u.id=p.user_id where p.role='teacher'),'[]'::jsonb),
    'students',coalesce((select jsonb_agg(jsonb_build_object(
      'id',s.id,'parent_name',s.parent_name,'child_name',s.child_name,'track',s.track,'created_at',s.created_at,
      'teacher_id',s.created_by,'teacher_email',u.email,'teacher_name',coalesce(nullif(p.display_name,''),u.email)
    ) order by s.created_at desc) from public.students s left join auth.users u on u.id=s.created_by left join public.profiles p on p.user_id=s.created_by),'[]'::jsonb),
    'lessons',coalesce((select jsonb_agg(jsonb_build_object(
      'id',l.id,'slot_id',l.slot_id,'title',l.title,'starts_at',l.starts_at,'ends_at',l.ends_at,'status',l.status,
      'student_id',l.student_id,'child_name',s.child_name,'teacher_id',l.teacher_id,'teacher_email',u.email,
      'teacher_name',coalesce(nullif(p.display_name,''),u.email)
    ) order by l.starts_at desc) from public.ns_lessons l left join public.students s on s.id=l.student_id
      left join auth.users u on u.id=l.teacher_id left join public.profiles p on p.user_id=l.teacher_id),'[]'::jsonb),
    'slots',coalesce((select jsonb_agg(jsonb_build_object(
      'id',a.id,'teacher_id',a.teacher_id,'teacher_email',u.email,'teacher_name',coalesce(nullif(p.display_name,''),u.email),
      'starts_at',a.starts_at,'ends_at',a.ends_at,'track',a.track,'status',a.status
    ) order by a.starts_at) from public.ns_availability a left join auth.users u on u.id=a.teacher_id
      left join public.profiles p on p.user_id=a.teacher_id),'[]'::jsonb),
    'subscriptions',coalesce((select jsonb_agg(jsonb_build_object(
      'id',sub.id,'student_id',sub.student_id,'student_name',s.child_name,'plan_name',sub.plan_name,
      'frequency',sub.frequency,'status',sub.status,'credits_remaining',sub.credits_remaining,'renews_at',sub.renews_at
    ) order by sub.updated_at desc) from public.ns_subscriptions sub left join public.students s on s.id=sub.student_id),'[]'::jsonb),
    'totals',jsonb_build_object(
      'teachers',(select count(*) from public.profiles where role='teacher'),
      'active_teachers',(select count(*) from public.profiles where role='teacher' and status='active'),
      'suspended_teachers',(select count(*) from public.profiles where role='teacher' and status='suspended'),
      'students',(select count(*) from public.students),'lessons',(select count(*) from public.ns_lessons),
      'upcoming_slots',(select count(*) from public.ns_availability where status='available' and starts_at>now()),
      'subscriptions',(select count(*) from public.ns_subscriptions),
      'active_subscriptions',(select count(*) from public.ns_subscriptions where status='active')
    )
  ) into result;
  return result;
end; $$;

create or replace function public.ns_admin_set_teacher_role(p_user_id uuid,p_role text)
returns jsonb language plpgsql security definer set search_path=public,auth,pg_temp
as $$
begin
  if auth.uid() is null or not exists(select 1 from public.profiles p where p.user_id=auth.uid() and (p.is_admin or p.role='admin') and p.status='active') then raise exception 'Accès réservé à l’administrateur.'; end if;
  if p_user_id is null or p_user_id=auth.uid() then raise exception 'Utilisateur invalide.'; end if;
  if p_role not in ('teacher','parent') then raise exception 'Rôle non autorisé.'; end if;
  if exists(select 1 from public.profiles where user_id=p_user_id and is_admin=true) then raise exception 'Un administrateur ne peut pas être rétrogradé depuis cette action.'; end if;
  insert into public.profiles(user_id,role,status) values(p_user_id,p_role,'active')
  on conflict(user_id) do update set role=excluded.role,status='active',updated_at=now();
  return jsonb_build_object('ok',true,'user_id',p_user_id,'role',p_role);
end; $$;

create or replace function public.ns_admin_set_teacher_role_by_email(p_email text,p_role text)
returns jsonb language plpgsql security definer set search_path=public,auth,pg_temp
as $$
declare target_id uuid;
begin
  if auth.uid() is null or not exists(select 1 from public.profiles p where p.user_id=auth.uid() and (p.is_admin or p.role='admin') and p.status='active') then raise exception 'Accès réservé à l’administrateur.'; end if;
  if p_email is null or length(trim(p_email))<5 then raise exception 'Adresse e-mail invalide.'; end if;
  if p_role not in ('teacher','parent') then raise exception 'Rôle non autorisé.'; end if;
  select id into target_id from auth.users where lower(email)=lower(trim(p_email)) limit 1;
  if target_id is null or target_id=auth.uid() then raise exception 'Compte introuvable ou non modifiable.'; end if;
  if exists(select 1 from public.profiles where user_id=target_id and is_admin=true) then raise exception 'Ce compte est administrateur.'; end if;
  insert into public.profiles(user_id,role,status) values(target_id,p_role,'active')
  on conflict(user_id) do update set role=excluded.role,status='active',updated_at=now();
  return jsonb_build_object('ok',true,'role',p_role);
end; $$;

create or replace function public.ns_admin_update_teacher(p_user_id uuid,p_display_name text)
returns jsonb language plpgsql security definer set search_path=public,auth,pg_temp
as $$
begin
  if auth.uid() is null or not exists(select 1 from public.profiles p where p.user_id=auth.uid() and (p.is_admin or p.role='admin') and p.status='active') then raise exception 'Accès réservé à l’administrateur.'; end if;
  if p_user_id is null or length(trim(coalesce(p_display_name,'')))<2 or length(p_display_name)>100 then raise exception 'Nom affiché invalide.'; end if;
  update public.profiles set display_name=trim(p_display_name),updated_at=now() where user_id=p_user_id and role='teacher';
  if not found then raise exception 'Professeur introuvable.'; end if;
  return jsonb_build_object('ok',true);
end; $$;

create or replace function public.ns_admin_reassign_student(p_student_id uuid,p_teacher_id uuid)
returns jsonb language plpgsql security definer set search_path=public,auth,pg_temp
as $$
begin
  if auth.uid() is null or not exists(select 1 from public.profiles p where p.user_id=auth.uid() and (p.is_admin or p.role='admin') and p.status='active') then raise exception 'Accès réservé à l’administrateur.'; end if;
  if not exists(select 1 from public.profiles where user_id=p_teacher_id and role='teacher' and status='active') then raise exception 'Le professeur de destination est introuvable ou suspendu.'; end if;
  if exists(select 1 from public.ns_live_session_students ls join public.ns_live_sessions l on l.id=ls.session_id where ls.student_id=p_student_id and l.status='active') then raise exception 'Termine la visioconférence active avant de déplacer cet élève.'; end if;
  update public.students set created_by=p_teacher_id where id=p_student_id;
  if not found then raise exception 'Élève introuvable.'; end if;
  update public.homework_assignments set teacher_id=p_teacher_id where student_id=p_student_id;
  update public.ns_lessons set teacher_id=p_teacher_id where student_id=p_student_id;
  update public.ns_availability a set teacher_id=p_teacher_id from public.ns_lessons l where l.student_id=p_student_id and l.slot_id=a.id;
  return jsonb_build_object('ok',true,'teacher_id',p_teacher_id);
end; $$;

create or replace function public.ns_admin_update_lesson(p_lesson_id uuid,p_teacher_id uuid,p_title text,p_starts_at timestamptz,p_ends_at timestamptz,p_status text)
returns jsonb language plpgsql security definer set search_path=public,auth,pg_temp
as $$
declare sid uuid;
begin
  if auth.uid() is null or not exists(select 1 from public.profiles p where p.user_id=auth.uid() and (p.is_admin or p.role='admin') and p.status='active') then raise exception 'Accès réservé à l’administrateur.'; end if;
  if p_status not in ('confirmed','completed','cancelled','pending') or p_starts_at is null or p_ends_at is null or p_ends_at<=p_starts_at or length(trim(coalesce(p_title,'')))<2 or length(p_title)>120 then raise exception 'Informations de cours invalides.'; end if;
  if not exists(select 1 from public.profiles where user_id=p_teacher_id and role='teacher' and status='active') then raise exception 'Le professeur choisi est introuvable ou suspendu.'; end if;
  if exists(select 1 from public.ns_lessons l where l.teacher_id=p_teacher_id and l.id<>p_lesson_id and l.status in ('confirmed','pending') and l.starts_at<p_ends_at and l.ends_at>p_starts_at) then raise exception 'Ce professeur a déjà un cours sur ce créneau.'; end if;
  update public.ns_lessons set teacher_id=p_teacher_id,title=trim(p_title),starts_at=p_starts_at,ends_at=p_ends_at,status=p_status where id=p_lesson_id returning slot_id into sid;
  if not found then raise exception 'Cours introuvable.'; end if;
  if sid is not null then update public.ns_availability set teacher_id=p_teacher_id,starts_at=p_starts_at,ends_at=p_ends_at,status=case when p_status='cancelled' then 'available' else 'booked' end where id=sid; end if;
  return jsonb_build_object('ok',true);
end; $$;

drop policy if exists "Teachers read their students" on public.students;
create policy "Teachers read their students" on public.students for select to authenticated using(public.ns_active_teacher() and created_by=(select auth.uid()));
drop policy if exists "NS teachers create homework for own students" on public.homework_assignments;
create policy "NS teachers create homework for own students" on public.homework_assignments for insert to authenticated with check(
  teacher_id=(select auth.uid()) and public.ns_active_teacher()
  and exists(select 1 from public.students s where s.id=homework_assignments.student_id and s.created_by=(select auth.uid()))
);
drop policy if exists "NS teachers delete own homework" on public.homework_assignments;
create policy "NS teachers delete own homework" on public.homework_assignments for delete to authenticated using(teacher_id=(select auth.uid()) and public.ns_active_teacher());
drop policy if exists "NS teachers read own homework" on public.homework_assignments;
create policy "NS teachers read own homework" on public.homework_assignments for select to authenticated using(teacher_id=(select auth.uid()) and public.ns_active_teacher());

drop policy if exists "NS teachers read own submissions" on public.homework_submissions;
create policy "NS teachers read own submissions" on public.homework_submissions for select to authenticated using(public.ns_active_teacher() and exists(select 1 from public.homework_assignments a where a.id=homework_submissions.assignment_id and a.teacher_id=(select auth.uid())));
drop policy if exists "NS teachers review own submissions" on public.homework_submissions;
create policy "NS teachers review own submissions" on public.homework_submissions for update to authenticated using(public.ns_active_teacher() and exists(select 1 from public.homework_assignments a where a.id=homework_submissions.assignment_id and a.teacher_id=(select auth.uid()))) with check(public.ns_active_teacher() and exists(select 1 from public.homework_assignments a where a.id=homework_submissions.assignment_id and a.teacher_id=(select auth.uid())));

drop policy if exists "NS teacher manages availability" on public.ns_availability;
create policy "NS teacher manages availability" on public.ns_availability for all to authenticated using(teacher_id=(select auth.uid()) and public.ns_active_teacher()) with check(teacher_id=(select auth.uid()) and public.ns_active_teacher());
drop policy if exists "NS teacher manages lessons" on public.ns_lessons;
create policy "NS teacher manages lessons" on public.ns_lessons for all to authenticated using(teacher_id=(select auth.uid()) and public.ns_active_teacher()) with check(teacher_id=(select auth.uid()) and public.ns_active_teacher());
drop policy if exists "NS teacher manages subscriptions" on public.ns_subscriptions;
create policy "NS teacher manages subscriptions" on public.ns_subscriptions for all to authenticated using(public.ns_active_teacher() and exists(select 1 from public.students s where s.id=ns_subscriptions.student_id and s.created_by=(select auth.uid()))) with check(public.ns_active_teacher() and exists(select 1 from public.students s where s.id=ns_subscriptions.student_id and s.created_by=(select auth.uid())));

create or replace function public.create_student_access(p_parent_name text,p_child_name text,p_track text,p_student_code text,p_parent_code text)
returns jsonb language plpgsql security definer set search_path=public,extensions
as $$
declare sid uuid;
begin
  if auth.uid() is null or not exists(select 1 from public.profiles where user_id=auth.uid() and role='teacher' and status='active') then raise exception 'Accès réservé à la professeure active.'; end if;
  if length(trim(p_parent_name))<2 or length(trim(p_child_name))<2 then raise exception 'Nom manquant.'; end if;
  if p_track not in ('coran','arabe') then raise exception 'Parcours invalide.'; end if;
  if length(p_student_code)<10 or length(p_parent_code)<10 then raise exception 'Codes trop courts.'; end if;
  insert into public.students(parent_name,child_name,track,created_by) values(trim(p_parent_name),trim(p_child_name),p_track,auth.uid()) returning id into sid;
  insert into public.student_access_codes(student_id,role,code_hash) values(sid,'student',encode(digest(upper(trim(p_student_code)),'sha256'),'hex')),(sid,'parent',encode(digest(upper(trim(p_parent_code)),'sha256'),'hex'));
  return jsonb_build_object('ok',true,'student_id',sid);
end; $$;

create or replace function public.ns_teacher_list_students()
returns table(student_id uuid,parent_name text,child_name text,track text,created_at timestamptz,student_access_active boolean,parent_access_active boolean)
language plpgsql security definer set search_path=public
as $$
begin
  if auth.uid() is null or not exists(select 1 from public.profiles p where p.user_id=auth.uid() and p.role='teacher' and p.status='active') then raise exception 'Accès réservé à la professeure active.'; end if;
  return query select s.id,s.parent_name,s.child_name,s.track,s.created_at,
    exists(select 1 from public.student_access_codes c where c.student_id=s.id and c.role='student' and c.revoked_at is null),
    exists(select 1 from public.student_access_codes c where c.student_id=s.id and c.role='parent' and c.revoked_at is null)
  from public.students s where s.created_by=auth.uid() order by s.created_at desc;
end; $$;

create or replace function public.ns_teacher_homework_students()
returns table(student_id uuid,child_name text,track text,upload_token text)
language plpgsql security definer set search_path=public
as $$
begin
  if auth.uid() is null or not exists(select 1 from public.profiles p where p.user_id=auth.uid() and p.role='teacher' and p.status='active') then raise exception 'Accès réservé à la professeure active.'; end if;
  return query select s.id,s.child_name,s.track,s.upload_token from public.students s where s.created_by=auth.uid() order by s.child_name;
end; $$;

create or replace function public.ns_teacher_end_live_session(p_session_id uuid)
returns jsonb language plpgsql security definer set search_path=public
as $$
declare changed integer;
begin
  update public.ns_live_sessions set status='ended',ended_at=now() where id=p_session_id and teacher_id=auth.uid() and status='active'
    and exists(select 1 from public.profiles where user_id=auth.uid() and role='teacher' and status='active');
  get diagnostics changed=row_count;
  if changed=0 then return jsonb_build_object('ok',false,'message','Séance introuvable, terminée ou compte suspendu.'); end if;
  return jsonb_build_object('ok',true);
end; $$;

create or replace function public.ns_teacher_live_room(p_session_id uuid)
returns jsonb language plpgsql security definer set search_path=public
as $$
declare result jsonb;
begin
  select jsonb_build_object('ok',true,'session_id',id,'room_name',room_name,'digital_samba_room_id',digital_samba_room_id,'digital_samba_room_slug',digital_samba_room_slug,'status',status)
  into result from public.ns_live_sessions where id=p_session_id and teacher_id=auth.uid() and status='active'
    and exists(select 1 from public.profiles where user_id=auth.uid() and role='teacher' and status='active');
  return coalesce(result,jsonb_build_object('ok',false,'message','Séance introuvable, terminée ou compte suspendu.'));
end; $$;

create or replace function public.ns_teacher_set_live_room(p_session_id uuid,p_room_id text,p_room_slug text)
returns jsonb language plpgsql security definer set search_path=public
as $$
declare changed integer;
begin
  if auth.uid() is null or not exists(select 1 from public.profiles where user_id=auth.uid() and role='teacher' and status='active') then raise exception 'Accès réservé à la professeure active.'; end if;
  if nullif(trim(p_room_id),'') is null or nullif(trim(p_room_slug),'') is null or length(p_room_id)>128 or length(p_room_slug)>128 then raise exception 'Identifiants de salle invalides.'; end if;
  update public.ns_live_sessions set digital_samba_room_id=p_room_id,digital_samba_room_slug=p_room_slug where id=p_session_id and teacher_id=auth.uid() and status='active'
    and (digital_samba_room_id is null or digital_samba_room_id=p_room_id) and (digital_samba_room_slug is null or digital_samba_room_slug=p_room_slug);
  get diagnostics changed=row_count;
  if changed=0 then return jsonb_build_object('ok',false,'message','Impossible d’associer la salle à cette séance.'); end if;
  return jsonb_build_object('ok',true);
end; $$;

create or replace function public.ns_teacher_start_live_session(p_student_ids uuid[])
returns jsonb language plpgsql security definer set search_path=public,extensions
as $$
declare sid uuid; room text; n integer;
begin
  if auth.uid() is null or not exists(select 1 from public.profiles where user_id=auth.uid() and role='teacher' and status='active') then raise exception 'Accès réservé à la professeure active.'; end if;
  if p_student_ids is null or cardinality(p_student_ids)<1 or cardinality(p_student_ids)>20 then raise exception 'Sélectionne entre 1 et 20 élèves.'; end if;
  select count(distinct s.id) into n from public.students s where s.id=any(p_student_ids) and s.created_by=auth.uid();
  if n<>cardinality(p_student_ids) then raise exception 'Un élève sélectionné est introuvable.'; end if;
  if exists(select 1 from public.ns_live_sessions where teacher_id=auth.uid() and status='active') then raise exception 'Une visioconférence est déjà active. Termine-la avant d’en lancer une autre.'; end if;
  room := 'ns-' || encode(extensions.gen_random_bytes(20),'hex');
  insert into public.ns_live_sessions(teacher_id,room_name,started_at,late_until,status) values(auth.uid(),room,now(),now()+interval '10 minutes','active') returning id into sid;
  insert into public.ns_live_session_students(session_id,student_id) select sid,student_id from unnest(p_student_ids) as u(student_id);
  return jsonb_build_object('ok',true,'session_id',sid,'started_at',now(),'late_until',now()+interval '10 minutes');
end; $$;

create or replace function public.ns_teacher_homework_folder_matches(p_student_id text,p_upload_token text)
returns boolean language sql stable security definer set search_path=public
as $$
  select auth.uid() is not null and exists(select 1 from public.students s
    join public.profiles p on p.user_id=auth.uid() and p.role='teacher' and p.status='active'
    where s.created_by=auth.uid() and s.id::text=p_student_id and s.upload_token=p_upload_token);
$$;

revoke all on function public.ns_admin_overview() from public,anon;
revoke all on function public.ns_admin_set_teacher_role(uuid,text) from public,anon;
revoke all on function public.ns_admin_set_teacher_role_by_email(text,text) from public,anon;
revoke all on function public.ns_admin_update_teacher(uuid,text) from public,anon;
revoke all on function public.ns_admin_reassign_student(uuid,uuid) from public,anon;
revoke all on function public.ns_admin_update_lesson(uuid,uuid,text,timestamptz,timestamptz,text) from public,anon;
grant execute on function public.ns_admin_overview() to authenticated;
grant execute on function public.ns_admin_set_teacher_role(uuid,text) to authenticated;
grant execute on function public.ns_admin_set_teacher_role_by_email(text,text) to authenticated;
grant execute on function public.ns_admin_update_teacher(uuid,text) to authenticated;
grant execute on function public.ns_admin_reassign_student(uuid,uuid) to authenticated;
grant execute on function public.ns_admin_update_lesson(uuid,uuid,text,timestamptz,timestamptz,text) to authenticated;
