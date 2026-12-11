ALTER TABLE public.matches
  ADD COLUMN IF NOT EXISTS current_innings integer NOT NULL DEFAULT 1,
  ADD COLUMN IF NOT EXISTS current_is_super_over boolean NOT NULL DEFAULT false;
ALTER TABLE public.matches
  DROP CONSTRAINT IF EXISTS matches_current_innings_check;
ALTER TABLE public.matches
  ADD CONSTRAINT matches_current_innings_check CHECK (current_innings >= 1);
-- Backfill from existing event ledgers so older matches reopen at their latest recorded innings.
UPDATE public.matches m
SET current_is_super_over = EXISTS (
  SELECT 1 FROM public.match_ball_events e
  WHERE e.match_id=m.id AND e.is_super_over=true
)
WHERE m.status IN ('live','completed');
UPDATE public.matches m
SET current_innings = COALESCE(
  (SELECT MAX(e.innings_number) FROM public.match_ball_events e
   WHERE e.match_id=m.id AND e.is_super_over=m.current_is_super_over),
  CASE WHEN m.current_is_super_over THEN 5 ELSE 1 END
)
WHERE m.status IN ('live','completed');
