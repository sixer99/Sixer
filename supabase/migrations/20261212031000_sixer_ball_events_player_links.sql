-- Link ball-by-ball records to the shared player directory while preserving legacy name-only events.
ALTER TABLE public.match_ball_events
  ADD COLUMN IF NOT EXISTS striker_player_id uuid REFERENCES public.players(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS non_striker_player_id uuid REFERENCES public.players(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS bowler_player_id uuid REFERENCES public.players(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS dismissed_batter_player_id uuid REFERENCES public.players(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS dismissed_batter_name text;
CREATE INDEX IF NOT EXISTS match_ball_events_striker_player_idx ON public.match_ball_events(striker_player_id);
CREATE INDEX IF NOT EXISTS match_ball_events_bowler_player_idx ON public.match_ball_events(bowler_player_id);
