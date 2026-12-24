-- NOUR & SAVOIR — devoirs PDF et retours photo
-- À exécuter une seule fois dans Supabase > SQL Editor.
-- Les élèves restent connectés par leur code personnel ; un jeton aléatoire
-- supplémentaire protège les fichiers stockés dans le bucket privé.

create extension if not exists pgcrypto;

alter table public.students add column if not exists upload_token text;
update public.students
set upload_token = encode(gen_random_bytes(24), 'hex')
where upload_token is null or upload_token = '';
alter table public.students alter column upload_token set default encode(gen_random_bytes(24), 'hex');
alter table public.students alter column upload_token set not null;

create table if not exists public.homework_assignments (
  id uuid primary key default gen_random_uuid(),
  teacher_id uuid not null references auth.users(id) on delete cascade,
  student_id uuid not null references public.students(id) on delete cascade,
  title text not null check (length(trim(title)) between 2 and 120),
  description text not null default '' check (length(description) <= 2000),
  track text not null check (track in ('arabe','coran')),
  file_path text not null,
  due_at timestamptz,
  created_at timestamptz not null default now()
);

create table if not exists public.homework_submissions (
  id uuid primary key default gen_random_uuid(),
  assignment_id uuid not null references public.homework_assignments(id) on delete cascade,
  student_id uuid not null references public.students(id) on delete cascade,
  file_path text not null,
  status text not null default 'submitted' check (status in ('submitted','reviewed')),
  teacher_comment text not null default '' check (length(teacher_comment) <= 2000),
  grade text not null default '' check (length(grade) <= 30),
  submitted_at timestamptz not null default now(),
  reviewed_at timestamptz
);

create index if not exists homework_assignments_student_created_idx on public.homework_assignments(student_id, created_at desc);
create index if not exists homework_assignments_teacher_created_idx on public.homework_assignments(teacher_id, created_at desc);
create index if not exists homework_submissions_assignment_submitted_idx on public.homework_submissions(assignment_id, submitted_at desc);

alter table public.homework_assignments enable row level security;
alter table public.homework_submissions enable row level security;

drop policy if exists "NS teachers read own homework" on public.homework_assignments;
create policy "NS teachers read own homework" on public.homework_assignments
for select to authenticated using (
  teacher_id = auth.uid()
  and exists (select 1 from public.profiles p where p.user_id = auth.uid() and p.role = 'teacher')
);
drop policy if exists "NS teachers create homework for own students" on public.homework_assignments;
create policy "NS teachers create homework for own students" on public.homework_assignments
for insert to authenticated with check (
  teacher_id = auth.uid()
  and exists (select 1 from public.profiles p where p.user_id = auth.uid() and p.role = 'teacher')
  and exists (select 1 from public.students s where s.id = student_id and s.created_by = auth.uid())
);
drop policy if exists "NS teachers delete own homework" on public.homework_assignments;
create policy "NS teachers delete own homework" on public.homework_assignments
for delete to authenticated using (
  teacher_id = auth.uid()
  and exists (select 1 from public.profiles p where p.user_id = auth.uid() and p.role = 'teacher')
);

drop policy if exists "NS teachers read own submissions" on public.homework_submissions;
create policy "NS teachers read own submissions" on public.homework_submissions
for select to authenticated using (
  exists (
    select 1 from public.homework_assignments a
    join public.profiles p on p.user_id = auth.uid() and p.role = 'teacher'
    where a.id = assignment_id and a.teacher_id = auth.uid()
  )
);
drop policy if exists "NS teachers review own submissions" on public.homework_submissions;
create policy "NS teachers review own submissions" on public.homework_submissions
for update to authenticated using (
  exists (
    select 1 from public.homework_assignments a
    join public.profiles p on p.user_id = auth.uid() and p.role = 'teacher'
    where a.id = assignment_id and a.teacher_id = auth.uid()
  )
) with check (
  exists (
    select 1 from public.homework_assignments a
    join public.profiles p on p.user_id = auth.uid() and p.role = 'teacher'
    where a.id = assignment_id and a.teacher_id = auth.uid()
  )
);

create or replace function public.verify_access_code(p_code text)
returns jsonb language plpgsql security definer set search_path=public, extensions
as $$
declare result jsonb;
begin
  if p_code is null or length(trim(p_code)) < 10 then
    return jsonb_build_object('ok', false);
  end if;
  select jsonb_build_object(
    'ok', true,
    'role', c.role,
    'track', s.track,
    'name', case when c.role = 'student' then s.child_name else s.parent_name end,
    'childName', s.child_name,
    'student_id', s.id,
    'upload_token', s.upload_token,
    -- Le code parent doit aussi recevoir son jeton dédié :
    -- le portail parent l'utilise pour consulter les réservations et le planning.
    'parent_portal_token', case when c.role = 'parent' then s.parent_portal_token else null end
  ) into result
  from public.student_access_codes c
  join public.students s on s.id = c.student_id
  where c.code_hash = encode(digest(upper(trim(p_code)), 'sha256'), 'hex')
    and c.revoked_at is null
  limit 1;
  return coalesce(result, jsonb_build_object('ok', false));
end;
$$;
revoke all on function public.verify_access_code(text) from public;
grant execute on function public.verify_access_code(text) to anon, authenticated;

create or replace function public.ns_teacher_homework_students()
returns table(student_id uuid, child_name text, track text, upload_token text)
language plpgsql security definer set search_path=public
as $$
begin
  if auth.uid() is null or not exists (
    select 1 from public.profiles p where p.user_id = auth.uid() and p.role = 'teacher'
  ) then
    raise exception 'Accès réservé à la professeure.';
  end if;
  return query
  select s.id, s.child_name, s.track, s.upload_token
  from public.students s
  where s.created_by = auth.uid()
  order by s.child_name;
end;
$$;
revoke all on function public.ns_teacher_homework_students() from public, anon;
grant execute on function public.ns_teacher_homework_students() to authenticated;

create or replace function public.ns_student_list_homework(p_student_id uuid, p_upload_token text)
returns table(
  assignment_id uuid,
  title text,
  description text,
  track text,
  file_path text,
  due_at timestamptz,
  created_at timestamptz,
  submission_id uuid,
  submission_file_path text,
  submission_status text,
  teacher_comment text,
  grade text,
  submitted_at timestamptz
)
language plpgsql security definer set search_path=public
as $$
begin
  if p_student_id is null or p_upload_token is null or not exists (
    select 1 from public.students s where s.id = p_student_id and s.upload_token = p_upload_token
  ) then
    raise exception 'Session élève invalide. Reconnecte-toi avec ton code.';
  end if;
  return query
  select a.id, a.title, a.description, a.track, a.file_path, a.due_at, a.created_at,
         sub.id, sub.file_path, sub.status, sub.teacher_comment, sub.grade, sub.submitted_at
  from public.homework_assignments a
  left join lateral (
    select h.id, h.file_path, h.status, h.teacher_comment, h.grade, h.submitted_at
    from public.homework_submissions h
    where h.assignment_id = a.id and h.student_id = p_student_id
    order by h.submitted_at desc
    limit 1
  ) sub on true
  where a.student_id = p_student_id
  order by a.created_at desc;
end;
$$;
revoke all on function public.ns_student_list_homework(uuid, text) from public;
grant execute on function public.ns_student_list_homework(uuid, text) to anon, authenticated;

create or replace function public.ns_student_submit_homework(
  p_student_id uuid, p_upload_token text, p_assignment_id uuid, p_file_path text
) returns jsonb
language plpgsql security definer set search_path=public
as $$
declare
  a public.homework_assignments%rowtype;
  sid uuid;
begin
  if p_student_id is null or p_upload_token is null or not exists (
    select 1 from public.students s where s.id = p_student_id and s.upload_token = p_upload_token
  ) then
    raise exception 'Session élève invalide. Reconnecte-toi avec ton code.';
  end if;
  select * into a from public.homework_assignments
  where id = p_assignment_id and student_id = p_student_id;
  if not found then raise exception 'Ce devoir ne correspond pas à ton compte.'; end if;
  if p_file_path is null
     or p_file_path not like p_student_id::text || '/' || p_upload_token || '/submissions/%'
     or p_file_path !~* '\.(jpg|jpeg|png|webp)$' then
    raise exception 'Le fichier doit être une photo JPG, PNG ou WEBP associée à ce devoir.';
  end if;
  insert into public.homework_submissions(assignment_id, student_id, file_path)
  values (p_assignment_id, p_student_id, p_file_path)
  returning id into sid;
  return jsonb_build_object('ok', true, 'submission_id', sid);
end;
$$;
revoke all on function public.ns_student_submit_homework(uuid, text, uuid, text) from public;
grant execute on function public.ns_student_submit_homework(uuid, text, uuid, text) to anon, authenticated;

insert into storage.buckets(id, name, public, file_size_limit, allowed_mime_types)
values ('ns-homework', 'ns-homework', false, 12582912,
        array['application/pdf','image/jpeg','image/png','image/webp'])
on conflict (id) do update set
  public = false,
  file_size_limit = 12582912,
  allowed_mime_types = array['application/pdf','image/jpeg','image/png','image/webp'];

drop policy if exists "NS teacher read homework files" on storage.objects;
create policy "NS teacher read homework files" on storage.objects
for select to authenticated using (
  bucket_id = 'ns-homework'
  and exists (
    select 1 from public.students s
    join public.profiles p on p.user_id = auth.uid() and p.role = 'teacher'
    where s.created_by = auth.uid()
      and s.id::text = (storage.foldername(name))[1]
      and s.upload_token = (storage.foldername(name))[2]
  )
);
drop policy if exists "NS teacher upload assignment PDFs" on storage.objects;
create policy "NS teacher upload assignment PDFs" on storage.objects
for insert to authenticated with check (
  bucket_id = 'ns-homework'
  and (storage.foldername(name))[3] = 'assignments'
  and name ~* '\.pdf$'
  and exists (
    select 1 from public.students s
    join public.profiles p on p.user_id = auth.uid() and p.role = 'teacher'
    where s.created_by = auth.uid()
      and s.id::text = (storage.foldername(name))[1]
      and s.upload_token = (storage.foldername(name))[2]
  )
);
drop policy if exists "NS teacher delete homework files" on storage.objects;
create policy "NS teacher delete homework files" on storage.objects
for delete to authenticated using (
  bucket_id = 'ns-homework'
  and exists (
    select 1 from public.students s
    join public.profiles p on p.user_id = auth.uid() and p.role = 'teacher'
    where s.created_by = auth.uid()
      and s.id::text = (storage.foldername(name))[1]
      and s.upload_token = (storage.foldername(name))[2]
  )
);
drop policy if exists "NS student read own homework files" on storage.objects;
create policy "NS student read own homework files" on storage.objects
for select to anon, authenticated using (
  bucket_id = 'ns-homework'
  and exists (
    select 1 from public.students s
    where s.id::text = (storage.foldername(name))[1]
      and s.upload_token = (storage.foldername(name))[2]
  )
);
drop policy if exists "NS student upload own homework photos" on storage.objects;
create policy "NS student upload own homework photos" on storage.objects
for insert to anon, authenticated with check (
  bucket_id = 'ns-homework'
  and (storage.foldername(name))[3] = 'submissions'
  and name ~* '\.(jpg|jpeg|png|webp)$'
  and exists (
    select 1 from public.students s
    where s.id::text = (storage.foldername(name))[1]
      and s.upload_token = (storage.foldername(name))[2]
  )
);



-- Renforcement des règles Storage : les vérifications passent par des fonctions
-- SECURITY DEFINER afin que les politiques puissent valider le jeton sans
-- dépendre des règles RLS de la table students.
create or replace function public.ns_homework_token_matches(p_student_id text, p_upload_token text)
returns boolean
language sql stable security definer set search_path = public
as $$
  select exists (
    select 1 from public.students s
    where s.id::text = p_student_id and s.upload_token = p_upload_token
  );
$$;

create or replace function public.ns_teacher_homework_folder_matches(p_student_id text, p_upload_token text)
returns boolean
language sql stable security definer set search_path = public
as $$
  select auth.uid() is not null and exists (
    select 1
    from public.students s
    join public.profiles p on p.user_id = auth.uid() and p.role = 'teacher'
    where s.created_by = auth.uid()
      and s.id::text = p_student_id
      and s.upload_token = p_upload_token
  );
$$;

revoke all on function public.ns_homework_token_matches(text, text) from public;
grant execute on function public.ns_homework_token_matches(text, text) to anon, authenticated;
revoke all on function public.ns_teacher_homework_folder_matches(text, text) from public;
grant execute on function public.ns_teacher_homework_folder_matches(text, text) to authenticated;

drop policy if exists "NS teacher read homework files" on storage.objects;
create policy "NS teacher read homework files" on storage.objects
for select to authenticated using (
  bucket_id = 'ns-homework'
  and public.ns_teacher_homework_folder_matches(
    (storage.foldername(name))[1],
    (storage.foldername(name))[2]
  )
);

drop policy if exists "NS teacher upload assignment PDFs" on storage.objects;
create policy "NS teacher upload assignment PDFs" on storage.objects
for insert to authenticated with check (
  bucket_id = 'ns-homework'
  and (storage.foldername(name))[3] = 'assignments'
  and name ~* '\.pdf$'
  and public.ns_teacher_homework_folder_matches(
    (storage.foldername(name))[1],
    (storage.foldername(name))[2]
  )
);

drop policy if exists "NS teacher delete homework files" on storage.objects;
create policy "NS teacher delete homework files" on storage.objects
for delete to authenticated using (
  bucket_id = 'ns-homework'
  and public.ns_teacher_homework_folder_matches(
    (storage.foldername(name))[1],
    (storage.foldername(name))[2]
  )
);

drop policy if exists "NS student read own homework files" on storage.objects;
create policy "NS student read own homework files" on storage.objects
for select to anon, authenticated using (
  bucket_id = 'ns-homework'
  and public.ns_homework_token_matches(
    (storage.foldername(name))[1],
    (storage.foldername(name))[2]
  )
);

drop policy if exists "NS student upload own homework photos" on storage.objects;
create policy "NS student upload own homework photos" on storage.objects
for insert to anon, authenticated with check (
  bucket_id = 'ns-homework'
  and (storage.foldername(name))[3] = 'submissions'
  and name ~* '\.(jpg|jpeg|png|webp)$'
  and public.ns_homework_token_matches(
    (storage.foldername(name))[1],
    (storage.foldername(name))[2]
  )
);



-- Adaptation des fiches à l'âge réel de chaque enfant (4 à 17 ans).
alter table public.students add column if not exists age_years integer;
do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conname = 'students_age_years_range'
      and conrelid = 'public.students'::regclass
  ) then
    alter table public.students
      add constraint students_age_years_range
      check (age_years is null or age_years between 4 and 17);
  end if;
end $$;

drop function if exists public.ns_teacher_homework_students();
create function public.ns_teacher_homework_students()
returns table(student_id uuid, child_name text, track text, upload_token text, age_years integer)
language plpgsql security definer set search_path=public
as $$
begin
  if auth.uid() is null or not exists (
    select 1 from public.profiles p where p.user_id = auth.uid() and p.role = 'teacher'
  ) then
    raise exception 'Accès réservé à la professeure.';
  end if;
  return query
  select s.id, s.child_name, s.track, s.upload_token, s.age_years
  from public.students s
  where s.created_by = auth.uid()
  order by s.child_name;
end;
$$;
revoke all on function public.ns_teacher_homework_students() from public, anon;
grant execute on function public.ns_teacher_homework_students() to authenticated;

create or replace function public.ns_teacher_update_student_age(p_student_id uuid, p_age_years integer)
returns jsonb
language plpgsql security definer set search_path=public
as $$
begin
  if auth.uid() is null or not exists (
    select 1 from public.profiles p where p.user_id = auth.uid() and p.role = 'teacher'
  ) then
    raise exception 'Accès réservé à la professeure.';
  end if;
  if p_age_years is not null and p_age_years not between 4 and 17 then
    raise exception 'L’âge doit être compris entre 4 et 17 ans.';
  end if;
  update public.students
  set age_years = p_age_years
  where id = p_student_id and created_by = auth.uid();
  if not found then raise exception 'Élève introuvable pour ce compte.'; end if;
  return jsonb_build_object('ok', true, 'age_years', p_age_years);
end;
$$;
revoke all on function public.ns_teacher_update_student_age(uuid, integer) from public, anon;
grant execute on function public.ns_teacher_update_student_age(uuid, integer) to authenticated;
