-- Store fielding attribution for catches, stumpings, and run-outs.
ALTER TABLE public.match_ball_events
  ADD COLUMN IF NOT EXISTS fielder_player_id uuid REFERENCES public.players(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS fielder_name text,
  ADD COLUMN IF NOT EXISTS fielder2_player_id uuid REFERENCES public.players(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS fielder2_name text,
  ADD COLUMN IF NOT EXISTS wicketkeeper_player_id uuid REFERENCES public.players(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS wicketkeeper_name text;
CREATE INDEX IF NOT EXISTS match_ball_events_fielder_player_idx ON public.match_ball_events(fielder_player_id);
CREATE INDEX IF NOT EXISTS match_ball_events_wicketkeeper_player_idx ON public.match_ball_events(wicketkeeper_player_id);
