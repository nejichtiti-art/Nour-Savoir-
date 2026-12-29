-- Multi-professor foundation and owner-only administration.
alter table public.profiles drop constraint if exists profiles_role_check;
alter table public.profiles
  add constraint profiles_role_check
  check (role in ('teacher','parent','admin'));

create or replace function public.ns_admin_overview()
returns jsonb language plpgsql security definer
set search_path = public, auth, pg_temp
as $$
declare result jsonb;
begin
  if auth.uid() is null or not exists (
    select 1 from public.profiles p where p.user_id = auth.uid() and p.role = 'admin'
  ) then raise exception 'Accès réservé à l’administrateur.'; end if;

  select jsonb_build_object(
    'teachers', coalesce((
      select jsonb_agg(jsonb_build_object(
        'user_id', p.user_id, 'email', u.email, 'created_at', p.created_at,
        'students_count', (select count(*) from public.students s where s.created_by = p.user_id),
        'lessons_count', (select count(*) from public.ns_lessons l where l.teacher_id = p.user_id),
        'upcoming_slots_count', (select count(*) from public.ns_availability a where a.teacher_id = p.user_id and a.status = 'available' and a.starts_at > now())
      ) order by p.created_at)
      from public.profiles p join auth.users u on u.id = p.user_id where p.role = 'teacher'
    ), '[]'::jsonb),
    'totals', jsonb_build_object(
      'teachers', (select count(*) from public.profiles where role = 'teacher'),
      'students', (select count(*) from public.students),
      'lessons', (select count(*) from public.ns_lessons),
      'upcoming_slots', (select count(*) from public.ns_availability where status = 'available' and starts_at > now())
    )
  ) into result;
  return result;
end;
$$;
revoke all on function public.ns_admin_overview() from public, anon;
grant execute on function public.ns_admin_overview() to authenticated;

create or replace function public.ns_admin_set_teacher_role(p_user_id uuid,p_role text)
returns jsonb language plpgsql security definer
set search_path = public, auth, pg_temp
as $$
begin
  if auth.uid() is null or not exists (
    select 1 from public.profiles p where p.user_id = auth.uid() and p.role = 'admin'
  ) then raise exception 'Accès réservé à l’administrateur.'; end if;
  if p_user_id is null or p_user_id = auth.uid() then raise exception 'Utilisateur invalide.'; end if;
  if p_role not in ('teacher','parent') then raise exception 'Rôle non autorisé.'; end if;
  insert into public.profiles(user_id,role) values(p_user_id,p_role)
  on conflict(user_id) do update set role=excluded.role;
  return jsonb_build_object('ok',true,'user_id',p_user_id,'role',p_role);
end;
$$;
revoke all on function public.ns_admin_set_teacher_role(uuid,text) from public, anon;
grant execute on function public.ns_admin_set_teacher_role(uuid,text) to authenticated;
