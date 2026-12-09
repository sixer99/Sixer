-- Sixer schema extension for team short names and group membership
alter table public.teams
  add column if not exists short_name text;

create table if not exists public.group_team_members (
  group_id uuid not null references public.tournament_groups(id) on delete cascade,
  team_id uuid not null references public.teams(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (group_id, team_id)
);

alter table public.group_team_members enable row level security;

create policy "Users manage group team membership"
on public.group_team_members for all
using (
  exists (
    select 1
    from public.tournament_groups g
    join public.tournaments t on t.id = g.tournament_id
    where g.id = group_team_members.group_id and t.user_id = auth.uid()
  )
)
with check (
  exists (
    select 1
    from public.tournament_groups g
    join public.tournaments t on t.id = g.tournament_id
    where g.id = group_team_members.group_id and t.user_id = auth.uid()
  )
);

create index if not exists group_team_members_team_id_idx
on public.group_team_members(team_id);
