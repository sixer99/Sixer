-- Sixer user-role foundation.
-- Apply manually in Supabase Dashboard > SQL Editor after reviewing.
-- Do not allow users to select or assign their own roles.

create table if not exists public.user_roles (
  user_id uuid primary key references auth.users(id) on delete cascade,
  role text not null check (
    role in ('super_admin', 'tournament_organizer', 'scorer', 'viewer')
  ),
  assigned_by uuid references auth.users(id) on delete set null,
  assigned_at timestamptz not null default now()
);

alter table public.user_roles enable row level security;

-- SECURITY DEFINER allows the helper to check the role table without
-- triggering its own RLS policy recursively. Keep search_path fixed.
create or replace function public.is_sixer_super_admin()
returns boolean
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select exists (
    select 1
    from public.user_roles
    where user_id = auth.uid()
      and role = 'super_admin'
  );
$$;

revoke all on function public.is_sixer_super_admin() from public;
grant execute on function public.is_sixer_super_admin() to authenticated;

drop policy if exists "Users can read own role" on public.user_roles;
create policy "Users can read own role"
on public.user_roles for select
to authenticated
using (user_id = auth.uid() or public.is_sixer_super_admin());

drop policy if exists "Super admins manage user roles" on public.user_roles;
create policy "Super admins manage user roles"
on public.user_roles for all
to authenticated
using (public.is_sixer_super_admin())
with check (public.is_sixer_super_admin());

-- IMPORTANT: Bootstrap the first super_admin separately from the Supabase
-- SQL Editor using the verified account's auth.users UUID. Do not expose
-- role selection during public signup.
-- SQL privileges are required in addition to RLS policies.
-- RLS decides which rows are visible/mutable after table privileges allow access.
grant select, insert, update, delete on table public.user_roles to authenticated;
