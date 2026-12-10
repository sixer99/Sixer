-- Sixer Super Over tie-breaker support.
-- Super Over events remain linked to the original match, but are explicitly
-- flagged so tournament player statistics and group NRR can exclude them.

alter table public.match_ball_events
  add column if not exists is_super_over boolean not null default false;

alter table public.match_ball_events
  drop constraint if exists match_ball_events_innings_number_check;

alter table public.match_ball_events
  add constraint match_ball_events_innings_number_check
  check (innings_number between 1 and 6);

create index if not exists match_ball_events_super_over_idx
  on public.match_ball_events(match_id, is_super_over, innings_number, created_at);
