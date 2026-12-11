ALTER TABLE public.matches
  ADD COLUMN IF NOT EXISTS super_over_first_batting_team_id uuid REFERENCES public.teams(id) ON DELETE SET NULL;
