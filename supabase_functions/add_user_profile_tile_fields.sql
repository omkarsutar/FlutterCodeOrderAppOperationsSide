-- Run once in the Supabase SQL editor.
-- Adds the fields used by the Users list tile and refreshes view_users.

alter table public.users
  add column if not exists email text,
  add column if not exists phone text,
  add column if not exists avatar_url text,
  add column if not exists is_active boolean not null default true,
  add column if not exists is_available boolean not null default true;

-- Backfill profile fields from Supabase auth users.
update public.users u
set
  email = coalesce(u.email, au.email),
  phone = coalesce(u.phone, au.phone),
  avatar_url = coalesce(
    u.avatar_url,
    au.raw_user_meta_data->>'avatar_url',
    au.raw_user_meta_data->>'picture'
  )
from auth.users au
where u.user_id = au.id;

create or replace function public.handle_new_auth_user()
returns trigger
language plpgsql
security definer
set search_path = 'public'
AS $$
begin
  insert into public.users (
    user_id,
    full_name,
    email,
    phone,
    avatar_url,
    preferred_route_id,
    role_id,
    is_active,
    is_available,
    created_at,
    updated_at
  )
  values (
    new.id,
    coalesce(new.raw_user_meta_data->>'full_name', new.email),
    new.email,
    new.phone,
    coalesce(new.raw_user_meta_data->>'avatar_url', new.raw_user_meta_data->>'picture'),
    'e635e8fe-9f61-4c09-be8a-88ce10428f7f',
    'c0f5390a-3b3e-414c-a76c-8794b34277c0',
    true,
    true,
    now(),
    now()
  )
  on conflict (user_id) do update
  set
    email = excluded.email,
    phone = excluded.phone,
    avatar_url = excluded.avatar_url,
    full_name = coalesce(excluded.full_name, public.users.full_name),
    updated_at = now();

  return new;
end;
$$;

create or replace view public.view_users as
select
  u.user_id,
  u.full_name,
  u.role_id,
  u.preferred_route_id,
  u.email,
  u.phone,
  u.avatar_url,
  u.is_active,
  u.is_available,
  u.created_at,
  u.updated_at,
  r.role_name as role_id_label,
  rt.route_name as preferred_route_id_label
from public.users u
left join public.rbac_roles r on u.role_id = r.role_id
left join public.routes rt on u.preferred_route_id = rt.route_id;
