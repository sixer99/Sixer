CREATE TABLE IF NOT EXISTS public.match_innings_lineups (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  match_id uuid NOT NULL REFERENCES public.matches(id) ON DELETE CASCADE,
  innings_number integer NOT NULL CHECK (innings_number >= 1),
  is_super_over boolean NOT NULL DEFAULT false,
  striker_player_id uuid REFERENCES public.players(id) ON DELETE SET NULL,
  striker_name text,
  non_striker_player_id uuid REFERENCES public.players(id) ON DELETE SET NULL,
  non_striker_name text,
  bowler_player_id uuid REFERENCES public.players(id) ON DELETE SET NULL,
  bowler_name text,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE(match_id, innings_number, is_super_over)
);
ALTER TABLE public.match_innings_lineups ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "Public can view innings lineups" ON public.match_innings_lineups;
CREATE POLICY "Public can view innings lineups" ON public.match_innings_lineups
  FOR SELECT USING (true);
DROP POLICY IF EXISTS "Authorized innings lineup insert" ON public.match_innings_lineups;
CREATE POLICY "Authorized innings lineup insert" ON public.match_innings_lineups
  FOR INSERT WITH CHECK (EXISTS (
    SELECT 1 FROM public.matches m
    WHERE m.id=match_innings_lineups.match_id
      AND public.can_score_sixer_tournament(m.tournament_id)
  ));
DROP POLICY IF EXISTS "Authorized innings lineup update" ON public.match_innings_lineups;
CREATE POLICY "Authorized innings lineup update" ON public.match_innings_lineups
  FOR UPDATE USING (EXISTS (
    SELECT 1 FROM public.matches m
    WHERE m.id=match_innings_lineups.match_id
      AND public.can_score_sixer_tournament(m.tournament_id)
  )) WITH CHECK (EXISTS (
    SELECT 1 FROM public.matches m
    WHERE m.id=match_innings_lineups.match_id
      AND public.can_score_sixer_tournament(m.tournament_id)
  ));
DROP POLICY IF EXISTS "Authorized innings lineup delete" ON public.match_innings_lineups;
CREATE POLICY "Authorized innings lineup delete" ON public.match_innings_lineups
  FOR DELETE USING (EXISTS (
    SELECT 1 FROM public.matches m
    WHERE m.id=match_innings_lineups.match_id
      AND public.can_score_sixer_tournament(m.tournament_id)
  ));
