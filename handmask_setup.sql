-- HANDMASK: configuração idempotente para o projeto Supabase existente.
-- Não apaga usuários, perfis, publicações ou imagens.
-- Execute no SQL Editor do MESMO projeto Supabase.

create extension if not exists pgcrypto;

-- 1. Completar os perfis existentes (sem recriar a tabela)
alter table public.profiles
  add column if not exists display_name text,
  add column if not exists username text,
  add column if not exists avatar_url text,
  add column if not exists bio text;

update public.profiles
set display_name = coalesce(nullif(display_name,''), 'Usuário HANDMASK'),
    username = coalesce(nullif(username,''), 'user_' || substr(replace(user_id::text,'-',''),1,10))
where display_name is null or display_name = '' or username is null or username = '';

create unique index if not exists profiles_username_unique
  on public.profiles (lower(username)) where username is not null and username <> '';

-- 2. Publicações
create table if not exists public.posts (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  body text not null default '',
  image_url text,
  created_at timestamptz not null default now(),
  constraint posts_body_length check (char_length(body) <= 1500),
  constraint posts_body_or_image check (length(trim(body)) > 0 or image_url is not null)
);
create index if not exists posts_created_at_idx on public.posts(created_at desc);
create index if not exists posts_user_id_idx on public.posts(user_id);

do $$ begin
  alter table public.posts add constraint posts_user_profile_fk
    foreign key (user_id) references public.profiles(user_id) on delete cascade;
exception when duplicate_object then null;
end $$;

-- 3. Interações
create table if not exists public.likes (
  post_id uuid not null references public.posts(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key(post_id,user_id)
);
create table if not exists public.comments (
  id uuid primary key default gen_random_uuid(),
  post_id uuid not null references public.posts(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  body text not null check (char_length(body) between 1 and 1000),
  created_at timestamptz not null default now()
);
create index if not exists comments_post_created_idx on public.comments(post_id,created_at);

do $$ begin
  alter table public.comments add constraint comments_user_profile_fk
    foreign key (user_id) references public.profiles(user_id) on delete cascade;
exception when duplicate_object then null;
end $$;
create table if not exists public.reposts (
  post_id uuid not null references public.posts(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key(post_id,user_id)
);

-- 4. Seguidores (follower_id segue following_id)
create table if not exists public.follows (
  follower_id uuid not null references public.profiles(user_id) on delete cascade,
  following_id uuid not null references public.profiles(user_id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (follower_id, following_id),
  constraint follows_no_self_follow check (follower_id <> following_id)
);
create index if not exists follows_following_idx on public.follows(following_id);

-- 5. RLS e políticas
alter table public.profiles enable row level security;
alter table public.posts enable row level security;
alter table public.likes enable row level security;
alter table public.comments enable row level security;
alter table public.reposts enable row level security;
alter table public.follows enable row level security;

drop policy if exists "Public can read profiles" on public.profiles;
create policy "Public can read profiles" on public.profiles for select using (true);
drop policy if exists "Users can update own profile" on public.profiles;
create policy "Users can update own profile" on public.profiles for update to authenticated
  using (auth.uid() = user_id) with check (auth.uid() = user_id);

drop policy if exists "Anyone can read posts" on public.posts;
create policy "Anyone can read posts" on public.posts for select using (true);
drop policy if exists "Authenticated users create own posts" on public.posts;
create policy "Authenticated users create own posts" on public.posts for insert to authenticated with check (auth.uid() = user_id);
drop policy if exists "Users delete own posts" on public.posts;
create policy "Users delete own posts" on public.posts for delete to authenticated using (auth.uid() = user_id);
drop policy if exists "Users update own posts" on public.posts;
create policy "Users update own posts" on public.posts for update to authenticated using (auth.uid() = user_id) with check (auth.uid() = user_id);

drop policy if exists "Anyone can read likes" on public.likes;
create policy "Anyone can read likes" on public.likes for select using (true);
drop policy if exists "Users manage own likes" on public.likes;
create policy "Users manage own likes" on public.likes for insert to authenticated with check (auth.uid() = user_id);
drop policy if exists "Users remove own likes" on public.likes;
create policy "Users remove own likes" on public.likes for delete to authenticated using (auth.uid() = user_id);

drop policy if exists "Anyone can read comments" on public.comments;
create policy "Anyone can read comments" on public.comments for select using (true);
drop policy if exists "Users create own comments" on public.comments;
create policy "Users create own comments" on public.comments for insert to authenticated with check (auth.uid() = user_id);
drop policy if exists "Users delete own comments" on public.comments;
create policy "Users delete own comments" on public.comments for delete to authenticated using (auth.uid() = user_id);

drop policy if exists "Anyone can read reposts" on public.reposts;
create policy "Anyone can read reposts" on public.reposts for select using (true);
drop policy if exists "Users create own reposts" on public.reposts;
create policy "Users create own reposts" on public.reposts for insert to authenticated with check (auth.uid() = user_id);
drop policy if exists "Users remove own reposts" on public.reposts;
create policy "Users remove own reposts" on public.reposts for delete to authenticated using (auth.uid() = user_id);

drop policy if exists "Public can read follows" on public.follows;
create policy "Public can read follows" on public.follows for select using (true);
drop policy if exists "Users can follow as themselves" on public.follows;
create policy "Users can follow as themselves" on public.follows for insert to authenticated
  with check (auth.uid() = follower_id and follower_id <> following_id);
drop policy if exists "Users can unfollow as themselves" on public.follows;
create policy "Users can unfollow as themselves" on public.follows for delete to authenticated
  using (auth.uid() = follower_id);

grant select on public.profiles, public.posts, public.likes, public.comments, public.reposts, public.follows to anon, authenticated;
grant update on public.profiles to authenticated;
grant insert, update, delete on public.posts to authenticated;
grant insert, delete on public.likes, public.reposts, public.comments, public.follows to authenticated;

-- 6. Buckets de imagens
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values ('post-images','post-images',true,8388608,array['image/jpeg','image/png','image/webp'])
on conflict(id) do update set public=true,file_size_limit=8388608,allowed_mime_types=array['image/jpeg','image/png','image/webp'];
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values ('profile-avatars','profile-avatars',true,5242880,array['image/jpeg','image/png','image/webp'])
on conflict(id) do update set public=true,file_size_limit=5242880,allowed_mime_types=array['image/jpeg','image/png','image/webp'];

drop policy if exists "Public read post images" on storage.objects;
create policy "Public read post images" on storage.objects for select using (bucket_id='post-images');
drop policy if exists "Users upload own post images" on storage.objects;
create policy "Users upload own post images" on storage.objects for insert to authenticated
  with check (bucket_id='post-images' and (storage.foldername(name))[1]=auth.uid()::text);
drop policy if exists "Users delete own post images" on storage.objects;
create policy "Users delete own post images" on storage.objects for delete to authenticated
  using (bucket_id='post-images' and (storage.foldername(name))[1]=auth.uid()::text);

drop policy if exists "Public read profile avatars" on storage.objects;
create policy "Public read profile avatars" on storage.objects for select using (bucket_id='profile-avatars');
drop policy if exists "Users upload own profile avatar" on storage.objects;
create policy "Users upload own profile avatar" on storage.objects for insert to authenticated
  with check (bucket_id='profile-avatars' and (storage.foldername(name))[1]=auth.uid()::text);
drop policy if exists "Users update own profile avatar" on storage.objects;
create policy "Users update own profile avatar" on storage.objects for update to authenticated
  using (bucket_id='profile-avatars' and (storage.foldername(name))[1]=auth.uid()::text)
  with check (bucket_id='profile-avatars' and (storage.foldername(name))[1]=auth.uid()::text);
drop policy if exists "Users delete own profile avatar" on storage.objects;
create policy "Users delete own profile avatar" on storage.objects for delete to authenticated
  using (bucket_id='profile-avatars' and (storage.foldername(name))[1]=auth.uid()::text);

-- Fim. O script pode ser executado novamente sem apagar os dados existentes.
