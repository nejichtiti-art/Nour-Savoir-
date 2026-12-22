-- NOUR & SAVOIR — enregistrements audio de la professeure pour les ateliers de prononciation
-- À exécuter une seule fois dans Supabase > SQL Editor.
insert into storage.buckets (id,name,public,file_size_limit,allowed_mime_types)
values ('ns-pronunciations','ns-pronunciations',true,10485760,array['audio/webm','audio/ogg','audio/mp4','audio/mpeg','audio/wav'])
on conflict (id) do update set public=true,file_size_limit=10485760,allowed_mime_types=excluded.allowed_mime_types;

create table if not exists public.pronunciation_audio (
 id uuid primary key default gen_random_uuid(),
 track text not null check(track in ('arabe','coran')),
 item_type text not null check(item_type in ('letters','words','phrases')),
 target_key text not null,
 target_label text not null,
 storage_path text not null,
 created_by uuid not null references auth.users(id) on delete cascade,
 updated_at timestamptz not null default now(),
 unique(track,item_type,target_key)
);
alter table public.pronunciation_audio enable row level security;

drop policy if exists "Public can read pronunciation audio catalog" on public.pronunciation_audio;
create policy "Public can read pronunciation audio catalog" on public.pronunciation_audio
for select to anon,authenticated using (true);

drop policy if exists "Teachers manage pronunciation audio" on public.pronunciation_audio;
create policy "Teachers manage pronunciation audio" on public.pronunciation_audio
for all to authenticated
using (exists(select 1 from public.profiles p where p.user_id=auth.uid() and p.role='teacher'))
with check (exists(select 1 from public.profiles p where p.user_id=auth.uid() and p.role='teacher'));

drop policy if exists "Teachers upload pronunciation files" on storage.objects;
create policy "Teachers upload pronunciation files" on storage.objects
for insert to authenticated with check (
 bucket_id='ns-pronunciations' and exists(select 1 from public.profiles p where p.user_id=auth.uid() and p.role='teacher')
);
drop policy if exists "Teachers update pronunciation files" on storage.objects;
create policy "Teachers update pronunciation files" on storage.objects
for update to authenticated using (
 bucket_id='ns-pronunciations' and exists(select 1 from public.profiles p where p.user_id=auth.uid() and p.role='teacher')
) with check (
 bucket_id='ns-pronunciations' and exists(select 1 from public.profiles p where p.user_id=auth.uid() and p.role='teacher')
);
drop policy if exists "Teachers delete pronunciation files" on storage.objects;
create policy "Teachers delete pronunciation files" on storage.objects
for delete to authenticated using (
 bucket_id='ns-pronunciations' and exists(select 1 from public.profiles p where p.user_id=auth.uid() and p.role='teacher')
);
