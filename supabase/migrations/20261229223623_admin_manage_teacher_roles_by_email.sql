create or replace function public.ns_admin_set_teacher_role_by_email(p_email text,p_role text)
returns jsonb language plpgsql security definer
set search_path = public, auth, pg_temp
as $$
declare target_id uuid;
begin
  if auth.uid() is null or not exists (
    select 1 from public.profiles p where p.user_id = auth.uid() and p.role = 'admin'
  ) then raise exception 'Accès réservé à l’administrateur.'; end if;
  if p_email is null or length(trim(p_email)) < 5 then raise exception 'Adresse e-mail invalide.'; end if;
  if p_role not in ('teacher','parent') then raise exception 'Rôle non autorisé.'; end if;
  select id into target_id from auth.users where lower(email)=lower(trim(p_email)) limit 1;
  if target_id is null or target_id=auth.uid() then raise exception 'Compte introuvable ou non modifiable.'; end if;
  insert into public.profiles(user_id,role) values(target_id,p_role)
  on conflict(user_id) do update set role=excluded.role;
  return jsonb_build_object('ok',true,'role',p_role);
end;
$$;
revoke all on function public.ns_admin_set_teacher_role_by_email(text,text) from public, anon;
grant execute on function public.ns_admin_set_teacher_role_by_email(text,text) to authenticated;
