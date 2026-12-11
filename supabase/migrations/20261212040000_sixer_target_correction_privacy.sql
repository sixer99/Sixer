ALTER TABLE public.match_target_corrections DROP COLUMN IF EXISTS updated_by;
REVOKE DELETE ON public.match_target_corrections FROM authenticated;
DROP POLICY IF EXISTS "Scorer can delete match target corrections" ON public.match_target_corrections;
