ALTER TABLE public.matches
  ADD COLUMN IF NOT EXISTS result_type text NOT NULL DEFAULT 'normal',
  ADD COLUMN IF NOT EXISTS walkover_winner_team_id uuid REFERENCES public.teams(id) ON DELETE SET NULL;
ALTER TABLE public.matches
  DROP CONSTRAINT IF EXISTS matches_result_type_check;
ALTER TABLE public.matches
  ADD CONSTRAINT matches_result_type_check CHECK (result_type IN ('normal','walkover'));
ALTER TABLE public.matches
  DROP CONSTRAINT IF EXISTS matches_walkover_winner_check;
ALTER TABLE public.matches
  ADD CONSTRAINT matches_walkover_winner_check CHECK (result_type <> 'walkover' OR walkover_winner_team_id IS NOT NULL);
