CREATE TABLE IF NOT EXISTS public.match_target_corrections (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  match_id uuid NOT NULL REFERENCES public.matches(id) ON DELETE CASCADE,
  innings_number integer NOT NULL CHECK (innings_number >= 1),
  target_runs integer NOT NULL CHECK (target_runs >= 1),
  reason text NOT NULL DEFAULT 'Old Scoring Mistake' CHECK (reason = 'Old Scoring Mistake'),
  updated_by uuid DEFAULT auth.uid() REFERENCES auth.users(id) ON DELETE SET NULL,
  updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE(match_id, innings_number)
);
ALTER TABLE public.match_target_corrections ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.match_target_corrections FROM anon;
REVOKE ALL ON public.match_target_corrections FROM authenticated;
GRANT SELECT ON public.match_target_corrections TO anon, authenticated;
GRANT INSERT, UPDATE, DELETE ON public.match_target_corrections TO authenticated;
DROP POLICY IF EXISTS "Public can read match target corrections" ON public.match_target_corrections;
CREATE POLICY "Public can read match target corrections" ON public.match_target_corrections FOR SELECT TO anon, authenticated USING (true);
DROP POLICY IF EXISTS "Scorer can create match target corrections" ON public.match_target_corrections;
CREATE POLICY "Scorer can create match target corrections" ON public.match_target_corrections FOR INSERT TO authenticated
WITH CHECK (public.can_score_sixer_tournament(match_id));
DROP POLICY IF EXISTS "Scorer can update match target corrections" ON public.match_target_corrections;
CREATE POLICY "Scorer can update match target corrections" ON public.match_target_corrections FOR UPDATE TO authenticated
USING (public.can_score_sixer_tournament(match_id))
WITH CHECK (public.can_score_sixer_tournament(match_id));
DROP POLICY IF EXISTS "Scorer can delete match target corrections" ON public.match_target_corrections;
CREATE POLICY "Scorer can delete match target corrections" ON public.match_target_corrections FOR DELETE TO authenticated
USING (public.can_score_sixer_tournament(match_id));
