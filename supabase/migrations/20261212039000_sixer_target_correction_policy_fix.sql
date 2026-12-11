-- The scoring permission helper accepts a tournament ID, not a match ID.
DROP POLICY IF EXISTS "Scorer can create match target corrections" ON public.match_target_corrections;
CREATE POLICY "Scorer can create match target corrections" ON public.match_target_corrections FOR INSERT TO authenticated
WITH CHECK (EXISTS (
  SELECT 1 FROM public.matches m
  WHERE m.id = match_target_corrections.match_id
    AND public.can_score_sixer_tournament(m.tournament_id)
));
DROP POLICY IF EXISTS "Scorer can update match target corrections" ON public.match_target_corrections;
CREATE POLICY "Scorer can update match target corrections" ON public.match_target_corrections FOR UPDATE TO authenticated
USING (EXISTS (
  SELECT 1 FROM public.matches m
  WHERE m.id = match_target_corrections.match_id
    AND public.can_score_sixer_tournament(m.tournament_id)
))
WITH CHECK (EXISTS (
  SELECT 1 FROM public.matches m
  WHERE m.id = match_target_corrections.match_id
    AND public.can_score_sixer_tournament(m.tournament_id)
));
DROP POLICY IF EXISTS "Scorer can delete match target corrections" ON public.match_target_corrections;
CREATE POLICY "Scorer can delete match target corrections" ON public.match_target_corrections FOR DELETE TO authenticated
USING (EXISTS (
  SELECT 1 FROM public.matches m
  WHERE m.id = match_target_corrections.match_id
    AND public.can_score_sixer_tournament(m.tournament_id)
));
