-- Persist explicit batting-first selection and custom all-out wicket limit.
ALTER TABLE public.matches
  ADD COLUMN IF NOT EXISTS batting_first_team_id uuid REFERENCES public.teams(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS wickets_limit integer NOT NULL DEFAULT 10;
ALTER TABLE public.matches
  DROP CONSTRAINT IF EXISTS matches_wickets_limit_check;
ALTER TABLE public.matches
  ADD CONSTRAINT matches_wickets_limit_check CHECK (wickets_limit >= 1);
UPDATE public.matches
SET batting_first_team_id = CASE
  WHEN toss_decision = 'bat' THEN toss_winner_team_id
  WHEN toss_decision = 'bowl' THEN CASE
    WHEN toss_winner_team_id = team_a_id THEN team_b_id
    WHEN toss_winner_team_id = team_b_id THEN team_a_id
    ELSE team_a_id
  END
  ELSE team_a_id
END
WHERE batting_first_team_id IS NULL;
