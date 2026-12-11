ALTER TABLE public.matches
  ADD COLUMN IF NOT EXISTS current_striker_player_id uuid REFERENCES public.players(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS current_striker_name text,
  ADD COLUMN IF NOT EXISTS current_non_striker_player_id uuid REFERENCES public.players(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS current_non_striker_name text,
  ADD COLUMN IF NOT EXISTS current_bowler_player_id uuid REFERENCES public.players(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS current_bowler_name text,
  ADD COLUMN IF NOT EXISTS innings_start_striker_player_id uuid REFERENCES public.players(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS innings_start_striker_name text,
  ADD COLUMN IF NOT EXISTS innings_start_non_striker_player_id uuid REFERENCES public.players(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS innings_start_non_striker_name text,
  ADD COLUMN IF NOT EXISTS innings_start_bowler_player_id uuid REFERENCES public.players(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS innings_start_bowler_name text;

ALTER TABLE public.match_ball_events
  ADD COLUMN IF NOT EXISTS striker_player_id_after uuid REFERENCES public.players(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS striker_name_after text,
  ADD COLUMN IF NOT EXISTS non_striker_player_id_after uuid REFERENCES public.players(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS non_striker_name_after text,
  ADD COLUMN IF NOT EXISTS bowler_player_id_after uuid REFERENCES public.players(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS bowler_name_after text;
