-- Allow Runs With Ball Count to deduct up to nine runs, matching the scoring keypad.
ALTER TABLE public.match_ball_events
  DROP CONSTRAINT IF EXISTS match_ball_events_penalty_runs_check;

ALTER TABLE public.match_ball_events
  ADD CONSTRAINT match_ball_events_penalty_runs_check
  CHECK (penalty_runs >= 0 AND penalty_runs <= 9);
