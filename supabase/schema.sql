-- Sixer initial Supabase database schema
-- Run this in Supabase Dashboard > SQL Editor > New query.
-- Firebase remains untouched as a backup.

create table if not exists public.tournaments (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  tournament_name text not null,
  tournament_year integer not null,
  start_date date not null,
  status text not null default 'active' check (status in ('active', 'completed', 'archived')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.teams (
  id uuid primary key default gen_random_uuid(),
  tournament_id uuid not null references public.tournaments(id) on delete cascade,
  team_name text not null,
  logo_url text,
  created_at timestamptz not null default now(),
  unique (tournament_id, team_name)
);

create table if not exists public.tournament_groups (
  id uuid primary key default gen_random_uuid(),
  tournament_id uuid not null references public.tournaments(id) on delete cascade,
  group_name text not null,
  created_at timestamptz not null default now(),
  unique (tournament_id, group_name)
);

alter table public.tournaments enable row level security;
alter table public.teams enable row level security;
alter table public.tournament_groups enable row level security;

create policy "Users manage their own tournaments"
on public.tournaments for all
using (user_id = auth.uid())
with check (user_id = auth.uid());

create policy "Users manage teams in their tournaments"
on public.teams for all
using (exists (
  select 1 from public.tournaments t
  where t.id = teams.tournament_id and t.user_id = auth.uid()
))
with check (exists (
  select 1 from public.tournaments t
  where t.id = teams.tournament_id and t.user_id = auth.uid()
));

create policy "Users manage groups in their tournaments"
on public.tournament_groups for all
using (exists (
  select 1 from public.tournaments t
  where t.id = tournament_groups.tournament_id and t.user_id = auth.uid()
))
with check (exists (
  select 1 from public.tournaments t
  where t.id = tournament_groups.tournament_id and t.user_id = auth.uid()
));

create index if not exists teams_tournament_id_idx on public.teams(tournament_id);
create index if not exists groups_tournament_id_idx on public.tournament_groups(tournament_id);
