-- Persist a scorer-editable Man of the Match selection.
ALTER TABLE public.matches
  ADD COLUMN IF NOT EXISTS motm_player_id uuid REFERENCES public.players(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS motm_player_name text;
