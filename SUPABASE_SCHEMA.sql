-- NOUR & SAVOIR : schéma initial des profils, élèves et codes d'accès.
-- À exécuter une seule fois dans Supabase > SQL Editor.
create extension if not exists pgcrypto;

create table if not exists public.profiles (
  user_id uuid primary key references auth.users(id) on delete cascade,
  role text not null default 'parent' check (role in ('teacher','parent')),
  created_at timestamptz not null default now()
);

create or replace function public.ns_new_profile()
returns trigger language plpgsql security definer set search_path = public
as $$ begin
  insert into public.profiles(user_id,role) values(new.id,'parent')
  on conflict(user_id) do nothing;
  return new;
end; $$;

drop trigger if exists ns_auth_user_created on auth.users;
create trigger ns_auth_user_created after insert on auth.users
for each row execute procedure public.ns_new_profile();

create table if not exists public.students (
  id uuid primary key default gen_random_uuid(),
  parent_name text not null,
  child_name text not null,
  track text not null check(track in ('coran','arabe')),
  created_by uuid not null references auth.users(id),
  created_at timestamptz not null default now()
);

create table if not exists public.student_access_codes (
  id uuid primary key default gen_random_uuid(),
  student_id uuid not null references public.students(id) on delete cascade,
  role text not null check(role in ('student','parent')),
  code_hash text not null unique,
  created_at timestamptz not null default now(),
  revoked_at timestamptz
);

alter table public.profiles enable row level security;
alter table public.students enable row level security;
alter table public.student_access_codes enable row level security;

drop policy if exists "Teachers read their students" on public.students;
create policy "Teachers read their students" on public.students
for select to authenticated using (
  exists(select 1 from public.profiles p where p.user_id=auth.uid() and p.role='teacher')
  and created_by=auth.uid()
);
drop policy if exists "Users read own profile" on public.profiles;
create policy "Users read own profile" on public.profiles
for select to authenticated using(user_id=auth.uid());

create or replace function public.create_student_access(
  p_parent_name text,p_child_name text,p_track text,p_student_code text,p_parent_code text
) returns jsonb language plpgsql security definer set search_path=public, extensions
as $$
declare sid uuid;
begin
  if auth.uid() is null or not exists(select 1 from public.profiles where user_id=auth.uid() and role='teacher') then
    raise exception 'Accès réservé à la professeure.';
  end if;
  if length(trim(p_parent_name))<2 or length(trim(p_child_name))<2 then raise exception 'Nom manquant.'; end if;
  if p_track not in ('coran','arabe') then raise exception 'Parcours invalide.'; end if;
  if length(p_student_code)<10 or length(p_parent_code)<10 then raise exception 'Codes trop courts.'; end if;
  insert into public.students(parent_name,child_name,track,created_by)
  values(trim(p_parent_name),trim(p_child_name),p_track,auth.uid()) returning id into sid;
  insert into public.student_access_codes(student_id,role,code_hash)
  values(sid,'student',encode(digest(upper(trim(p_student_code)),'sha256'),'hex')),
        (sid,'parent',encode(digest(upper(trim(p_parent_code)),'sha256'),'hex'));
  return jsonb_build_object('ok',true,'student_id',sid);
end; $$;

create or replace function public.verify_access_code(p_code text)
returns jsonb language plpgsql security definer set search_path=public, extensions
as $$
declare result jsonb;
begin
  if p_code is null or length(trim(p_code))<10 then return jsonb_build_object('ok',false); end if;
  select jsonb_build_object(
    'ok',true,
    'role',c.role,
    'track',s.track,
    'name',case when c.role='student' then s.child_name else s.parent_name end,
    'childName',s.child_name,
    'student_id',s.id
  ) into result
  from public.student_access_codes c join public.students s on s.id=c.student_id
  where c.code_hash=encode(digest(upper(trim(p_code)),'sha256'),'hex')
    and c.revoked_at is null limit 1;
  return coalesce(result,jsonb_build_object('ok',false));
end; $$;

revoke all on function public.create_student_access(text,text,text,text,text) from public;
grant execute on function public.create_student_access(text,text,text,text,text) to authenticated;
revoke all on function public.verify_access_code(text) from public;
grant execute on function public.verify_access_code(text) to anon,authenticated;

-- Après avoir créé le compte de la professeure dans Authentication > Users,
-- remplacez l'adresse ci-dessous puis exécutez cette commande séparément :
-- update public.profiles p set role='teacher'
-- from auth.users u where p.user_id=u.id and u.email='ADRESSE_EMAIL_PROFESSEURE';


-- Liste sécurisée des élèves de la professeure connectée.
create or replace function public.ns_teacher_list_students()
returns table(student_id uuid,parent_name text,child_name text,track text,created_at timestamptz,student_access_active boolean,parent_access_active boolean)
language plpgsql security definer set search_path=public
as $$
begin
 if auth.uid() is null or not exists(select 1 from public.profiles p where p.user_id=auth.uid() and p.role='teacher') then
  raise exception 'Accès réservé à la professeure.';
 end if;
 return query
 select s.id,s.parent_name,s.child_name,s.track,s.created_at,
  exists(select 1 from public.student_access_codes c where c.student_id=s.id and c.role='student' and c.revoked_at is null),
  exists(select 1 from public.student_access_codes c where c.student_id=s.id and c.role='parent' and c.revoked_at is null)
 from public.students s where s.created_by=auth.uid() order by s.created_at desc;
end;
$$;
revoke all on function public.ns_teacher_list_students() from public, anon;
grant execute on function public.ns_teacher_list_students() to authenticated;
