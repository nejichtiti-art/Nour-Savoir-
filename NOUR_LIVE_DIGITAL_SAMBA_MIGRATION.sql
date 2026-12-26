-- NOUR LIVE + Digital Samba
-- À exécuter une seule fois dans Supabase SQL Editor après NOUR_LIVE_SETUP.sql.
alter table public.ns_live_sessions
  add column if not exists digital_samba_room_id text unique;

create or replace function public.ns_teacher_live_room(p_session_id uuid)
returns jsonb language plpgsql security definer set search_path=public
as $$
declare result jsonb;
begin
 select jsonb_build_object(
   'ok',true,'session_id',id,
   'room_name',room_name,
   'digital_samba_room_id',digital_samba_room_id,
   'status',status
 ) into result
 from public.ns_live_sessions
 where id=p_session_id and teacher_id=auth.uid() and status='active'
 and exists(select 1 from public.profiles where user_id=auth.uid() and role='teacher');
 return coalesce(result,jsonb_build_object('ok',false,'message','Séance introuvable ou terminée.'));
end; $$;

create or replace function public.ns_teacher_set_live_room(p_session_id uuid,p_room_id text)
returns jsonb language plpgsql security definer set search_path=public
as $$
declare changed integer;
begin
 if auth.uid() is null or not exists(select 1 from public.profiles where user_id=auth.uid() and role='teacher') then
  raise exception 'Accès réservé à la professeure.';
 end if;
 if p_room_id is null or length(p_room_id)>128 then raise exception 'Identifiant de salle invalide.'; end if;
 update public.ns_live_sessions
 set digital_samba_room_id=p_room_id
 where id=p_session_id and teacher_id=auth.uid() and status='active'
 and (digital_samba_room_id is null or digital_samba_room_id=p_room_id);
 get diagnostics changed=row_count;
 if changed=0 then return jsonb_build_object('ok',false,'message','Impossible d’associer la salle à cette séance.'); end if;
 return jsonb_build_object('ok',true);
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
 and v.status='active' and v.digital_samba_room_id is not null
 and (p.first_joined_at is not null or now()<=v.late_until);
 if not found then return jsonb_build_object('ok',false,'message','Le délai de 10 minutes est dépassé ou la salle n’est pas encore prête.'); end if;
 select jsonb_build_object('ok',true,'session_id',v.id,'room_name',v.digital_samba_room_id,'student_name',s.child_name)
 into result from public.ns_live_sessions v
 join public.ns_live_session_students p on p.session_id=v.id and p.student_id=p_student_id
 join public.students s on s.id=p.student_id
 where v.id=p_session_id and v.status='active' and v.digital_samba_room_id is not null;
 return coalesce(result,jsonb_build_object('ok',false,'message','Séance introuvable.'));
end; $$;

revoke all on function public.ns_teacher_set_live_room(uuid,text) from public,anon;
grant execute on function public.ns_teacher_set_live_room(uuid,text) to authenticated;
revoke all on function public.ns_teacher_live_room(uuid) from public,anon;
grant execute on function public.ns_teacher_live_room(uuid) to authenticated;
revoke all on function public.ns_student_live_join(uuid,uuid,text) from public;
grant execute on function public.ns_student_live_join(uuid,uuid,text) to anon,authenticated;
notify pgrst, 'reload schema';
