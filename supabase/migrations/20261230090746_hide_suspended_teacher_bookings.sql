-- Hide slots from suspended teachers and reject bookings against inactive teacher accounts.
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
   join public.profiles tp on tp.user_id=a.teacher_id and tp.role='teacher' and tp.status='active'
   where a.status='available' and a.starts_at>now() and a.starts_at<now()+interval '14 days'
   and (a.track='both' or a.track=st.track) and not exists(select 1 from public.ns_lessons l where l.slot_id=a.id)),'[]'::jsonb),
  'subscription',(select jsonb_build_object('plan_name',sub.plan_name,'frequency',sub.frequency,'status',sub.status,
   'credits_remaining',sub.credits_remaining,'renews_at',sub.renews_at) from public.ns_subscriptions sub where sub.student_id=p_student_id limit 1)
 ) into result;
 return result;
end; $$;

create or replace function public.ns_parent_book_slot(p_student_id uuid,p_parent_token text,p_slot_id uuid)
returns jsonb language plpgsql security definer set search_path=public
as $$
declare st public.students%rowtype; slot public.ns_availability%rowtype;
begin
 select * into st from public.students where id=p_student_id and parent_portal_token=p_parent_token;
 if not found then raise exception 'Accès parent invalide.'; end if;
 select * into slot from public.ns_availability a where a.id=p_slot_id and a.status='available' and a.starts_at>now()
  and exists(select 1 from public.profiles p where p.user_id=a.teacher_id and p.role='teacher' and p.status='active') for update;
 if not found then raise exception 'Ce créneau n’est plus disponible.'; end if;
 if slot.track not in (st.track,'both') then raise exception 'Ce créneau ne correspond pas au parcours de votre enfant.'; end if;
 update public.ns_availability set status='booked' where id=p_slot_id and status='available';
 if not found then raise exception 'Ce créneau vient d’être réservé.'; end if;
 insert into public.ns_lessons(slot_id,teacher_id,student_id,title,starts_at,ends_at,status)
 values(slot.id,slot.teacher_id,st.id,case when st.track='coran' then 'Cours de Coran' else 'Cours d’arabe' end,slot.starts_at,slot.ends_at,'confirmed');
 return jsonb_build_object('ok',true);
end; $$;
