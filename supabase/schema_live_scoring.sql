-- Sixer Live Scoring schema (Phase 1)
-- Run in Supabase Dashboard > SQL Editor after schema.sql and schema_extension_teams_groups.sql.
-- Creates match records and a ball-by-ball scoring ledger with owner-scoped RLS.

create table if not exists public.matches (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  tournament_id uuid not null references public.tournaments(id) on delete cascade,
  team_a_id uuid not null references public.teams(id) on delete restrict,
  team_b_id uuid not null references public.teams(id) on delete restrict,
  match_name text,
  match_format text not null check (match_format in ('T6','T8','T10','T20','ODI','Test','Other')),
  overs_per_innings integer not null check (overs_per_innings between 1 and 500),
  innings_per_team integer not null default 1 check (innings_per_team in (1,2)),
  status text not null default 'scheduled' check (status in ('scheduled','live','completed','abandoned')),
  toss_winner_team_id uuid references public.teams(id) on delete set null,
  toss_decision text check (toss_decision in ('bat','bowl')),
  super_ball_enabled boolean not null default false,
  out_penalty_enabled boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (team_a_id <> team_b_id)
);

create table if not exists public.match_ball_events (
  id uuid primary key default gen_random_uuid(),
  match_id uuid not null references public.matches(id) on delete cascade,
  innings_number integer not null check (innings_number between 1 and 6),
  batting_team_id uuid not null references public.teams(id) on delete restrict,
  bowling_team_id uuid not null references public.teams(id) on delete restrict,
  over_number integer not null check (over_number >= 0),
  ball_number integer not null check (ball_number between 1 and 6),
  striker_name text not null,
  non_striker_name text not null,
  bowler_name text not null,
  batter_runs integer not null default 0 check (batter_runs between 0 and 100),
  extra_type text not null default 'none' check (extra_type in ('none','wide','no_ball','bye','leg_bye')),
  extra_runs integer not null default 0 check (extra_runs between 0 and 100),
  is_wicket boolean not null default false,
  wicket_type text,
  is_super_ball boolean not null default false,
  is_super_over boolean not null default false,
  penalty_runs integer not null default 0 check (penalty_runs between 0 and 6),
  note text,
  created_at timestamptz not null default now()
);

alter table public.matches enable row level security;
alter table public.match_ball_events enable row level security;

drop policy if exists "Users manage their own matches" on public.matches;
create policy "Users manage their own matches"
on public.matches for all
using (user_id = auth.uid())
with check (
  user_id = auth.uid()
  and exists (
    select 1 from public.tournaments t
    where t.id = matches.tournament_id and t.user_id = auth.uid()
  )
  and exists (
    select 1 from public.teams a
    where a.id = matches.team_a_id and a.tournament_id = matches.tournament_id
  )
  and exists (
    select 1 from public.teams b
    where b.id = matches.team_b_id and b.tournament_id = matches.tournament_id
  )
);

drop policy if exists "Users manage ball events in their matches" on public.match_ball_events;
create policy "Users manage ball events in their matches"
on public.match_ball_events for all
using (exists (
  select 1 from public.matches m
  where m.id = match_ball_events.match_id and m.user_id = auth.uid()
))
with check (exists (
  select 1 from public.matches m
  where m.id = match_ball_events.match_id and m.user_id = auth.uid()
));

create index if not exists matches_tournament_id_idx on public.matches(tournament_id);
create index if not exists matches_status_idx on public.matches(status);
create index if not exists match_ball_events_match_innings_idx
on public.match_ball_events(match_id, innings_number, created_at);

create index if not exists match_ball_events_super_over_idx
on public.match_ball_events(match_id, is_super_over, innings_number, created_at);
