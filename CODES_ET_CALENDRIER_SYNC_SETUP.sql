-- NOUR & SAVOIR — codes consultables par la professeure et planning élève synchronisé
-- Exécuter dans Supabase SQL Editor après PARENT_PORTAL_SETUP.sql.
alter table public.student_access_codes add column if not exists code_display text;

create or replace function public.create_student_access(
 p_parent_name text,p_child_name text,p_track text,p_student_code text,p_parent_code text
) returns jsonb language plpgsql security definer set search_path=public,extensions
as $$
declare sid uuid;
begin
 if auth.uid() is null or not exists(select 1 from public.profiles where user_id=auth.uid() and role='teacher') then raise exception 'Accès réservé à la professeure.'; end if;
 if length(trim(p_parent_name))<2 or length(trim(p_child_name))<2 then raise exception 'Nom manquant.'; end if;
 if p_track not in ('coran','arabe') then raise exception 'Parcours invalide.'; end if;
 if length(p_student_code)<10 or length(p_parent_code)<10 then raise exception 'Codes trop courts.'; end if;
 insert into public.students(parent_name,child_name,track,created_by) values(trim(p_parent_name),trim(p_child_name),p_track,auth.uid()) returning id into sid;
 insert into public.student_access_codes(student_id,role,code_hash,code_display)
 values(sid,'student',encode(digest(upper(trim(p_student_code)),'sha256'),'hex'),upper(trim(p_student_code))),
       (sid,'parent',encode(digest(upper(trim(p_parent_code)),'sha256'),'hex'),upper(trim(p_parent_code)));
 return jsonb_build_object('ok',true,'student_id',sid);
end; $$;
revoke all on function public.create_student_access(text,text,text,text,text) from public;
grant execute on function public.create_student_access(text,text,text,text,text) to authenticated;

create or replace function public.ns_teacher_list_access_codes()
returns table(student_id uuid,child_name text,parent_name text,track text,student_code text,parent_code text,created_at timestamptz)
language plpgsql security definer set search_path=public
as $$
begin
 if auth.uid() is null or not exists(select 1 from public.profiles where user_id=auth.uid() and role='teacher') then raise exception 'Accès réservé à la professeure.'; end if;
 return query select s.id,s.child_name,s.parent_name,s.track,
  max(c.code_display) filter(where c.role='student'),
  max(c.code_display) filter(where c.role='parent'),s.created_at
 from public.students s left join public.student_access_codes c on c.student_id=s.id and c.revoked_at is null
 where s.created_by=auth.uid() group by s.id order by s.created_at desc;
end; $$;
revoke all on function public.ns_teacher_list_access_codes() from public,anon;
grant execute on function public.ns_teacher_list_access_codes() to authenticated;

create or replace function public.ns_student_lessons(p_student_id uuid,p_upload_token text)
returns jsonb language plpgsql security definer set search_path=public
as $$
begin
 if not exists(select 1 from public.students where id=p_student_id and upload_token=p_upload_token) then return jsonb_build_object('ok',false,'message','Accès élève invalide.'); end if;
 return jsonb_build_object('ok',true,'lessons',coalesce((select jsonb_agg(jsonb_build_object('id',l.id,'title',l.title,'starts_at',l.starts_at,'ends_at',l.ends_at,'status',l.status) order by l.starts_at) from public.ns_lessons l where l.student_id=p_student_id and l.status<>'cancelled'),'[]'::jsonb));
end; $$;
revoke all on function public.ns_student_lessons(uuid,text) from public;
grant execute on function public.ns_student_lessons(uuid,text) to anon,authenticated;

create or replace function public.ns_teacher_regenerate_codes(p_student_id uuid)
returns jsonb language plpgsql security definer set search_path=public,extensions
as $$
declare st public.students%rowtype; sc text; pc text;
begin
 select * into st from public.students where id=p_student_id and created_by=auth.uid();
 if not found or not exists(select 1 from public.profiles where user_id=auth.uid() and role='teacher') then raise exception 'Élève introuvable ou accès refusé.'; end if;
 sc=(case when st.track='coran' then 'CORAN-' else 'ARABE-' end)||upper(substr(encode(extensions.gen_random_bytes(8),'hex'),1,8));
 pc='PARENT-'||upper(substr(encode(extensions.gen_random_bytes(8),'hex'),1,8));
 update public.student_access_codes set revoked_at=now() where student_id=p_student_id and revoked_at is null;
 insert into public.student_access_codes(student_id,role,code_hash,code_display)
 values(p_student_id,'student',encode(extensions.digest(sc,'sha256'),'hex'),sc),
       (p_student_id,'parent',encode(extensions.digest(pc,'sha256'),'hex'),pc);
 return jsonb_build_object('ok',true,'student_code',sc,'parent_code',pc);
end; $$;
revoke all on function public.ns_teacher_regenerate_codes(uuid) from public,anon;
grant execute on function public.ns_teacher_regenerate_codes(uuid) to authenticated;
