ALTER TABLE public.matches
  ADD COLUMN IF NOT EXISTS current_innings_completed boolean NOT NULL DEFAULT false;
