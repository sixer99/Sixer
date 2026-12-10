-- Add a clear fixture stage classification. Existing matches default to Group.
alter table public.matches
  add column if not exists match_stage text not null default 'Group'
  check (match_stage in ('Group', 'Eliminator', 'Quarter Final', 'Semi Final', 'Final', 'Other Knockout'));
