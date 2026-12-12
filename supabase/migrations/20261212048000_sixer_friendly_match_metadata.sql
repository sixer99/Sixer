-- Friendly matches reuse tournament teams but are classified separately.
-- Their results must not contribute to tournament standings or NRR.
alter table public.matches
  add column if not exists is_friendly boolean not null default false,
  add column if not exists match_date date,
  add column if not exists venue text;

create index if not exists matches_tournament_friendly_date_idx
  on public.matches (tournament_id, is_friendly, match_date);
