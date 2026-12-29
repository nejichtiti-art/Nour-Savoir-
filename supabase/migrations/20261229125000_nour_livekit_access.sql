-- NOUR LIVE — access controls for LiveKit, independent from Digital Samba.
-- These RPCs preserve the existing 10-minute late-join rule.

create or replace function public.ns_livekit_student_invitation(
  p_student_id uuid,
  p_upload_token text
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $function$
declare
  result jsonb;
begin
  if p_student_id is null
     or p_upload_token is null
     or not exists (
       select 1
       from public.students s
       where s.id = p_student_id
         and s.upload_token = p_upload_token
     ) then
    return jsonb_build_object('ok', false, 'message', 'Accès élève invalide.');
  end if;

  select jsonb_build_object(
    'ok', true,
    'session_id', v.id,
    'room_name', v.room_name,
    'student_name', s.child_name,
    'started_at', v.started_at,
    'late_until', v.late_until,
    'status',
      case
        when v.status = 'ended' then 'ended'
        when v.status <> 'active' then 'none'
        when now() > v.late_until and p.first_joined_at is null then 'expired'
        else 'active'
      end
  )
  into result
  from public.ns_live_sessions v
  join public.ns_live_session_students p on p.session_id = v.id
  join public.students s on s.id = p.student_id
  where p.student_id = p_student_id
  order by v.started_at desc
  limit 1;

  return coalesce(result, jsonb_build_object('ok', true, 'status', 'none'));
end;
$function$;

create or replace function public.ns_livekit_student_join(
  p_session_id uuid,
  p_student_id uuid,
  p_upload_token text
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $function$
declare
  result jsonb;
begin
  if p_session_id is null
     or p_student_id is null
     or p_upload_token is null
     or not exists (
       select 1
       from public.students s
       where s.id = p_student_id
         and s.upload_token = p_upload_token
     ) then
    return jsonb_build_object('ok', false, 'message', 'Accès élève invalide.');
  end if;

  update public.ns_live_session_students p
  set first_joined_at = coalesce(p.first_joined_at, now())
  from public.ns_live_sessions v
  where p.session_id = p_session_id
    and p.student_id = p_student_id
    and v.id = p.session_id
    and v.status = 'active'
    and (p.first_joined_at is not null or now() <= v.late_until);

  if not found then
    return jsonb_build_object(
      'ok', false,
      'message', 'Le délai de 10 minutes est dépassé ou cette invitation est inaccessible.'
    );
  end if;

  select jsonb_build_object(
    'ok', true,
    'session_id', v.id,
    'room_name', v.room_name,
    'student_name', s.child_name
  )
  into result
  from public.ns_live_sessions v
  join public.ns_live_session_students p
    on p.session_id = v.id and p.student_id = p_student_id
  join public.students s on s.id = p.student_id
  where v.id = p_session_id
    and v.status = 'active';

  return coalesce(result, jsonb_build_object('ok', false, 'message', 'Séance introuvable.'));
end;
$function$;

revoke all on function public.ns_livekit_student_invitation(uuid, text) from public;
revoke all on function public.ns_livekit_student_join(uuid, uuid, text) from public;
grant execute on function public.ns_livekit_student_invitation(uuid, text) to anon, authenticated;
grant execute on function public.ns_livekit_student_join(uuid, uuid, text) to anon, authenticated;
