-- Super Over rounds use innings numbers 5,6 then 7,8 and so on.
-- Remove the old upper bound so repeated tied rounds can be persisted.
ALTER TABLE public.match_ball_events
  DROP CONSTRAINT IF EXISTS match_ball_events_innings_number_check;
ALTER TABLE public.match_ball_events
  ADD CONSTRAINT match_ball_events_innings_number_check
  CHECK (innings_number >= 1);
