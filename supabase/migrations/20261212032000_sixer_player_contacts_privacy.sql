-- Keep player phone numbers out of the public player directory API.
CREATE TABLE IF NOT EXISTS public.player_contacts (
  player_id uuid PRIMARY KEY REFERENCES public.players(id) ON DELETE CASCADE,
  mobile_number text,
  updated_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE public.player_contacts ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.player_contacts FROM anon;
REVOKE ALL ON public.player_contacts FROM authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.player_contacts TO authenticated;
DROP POLICY IF EXISTS "Organizer can read player contacts" ON public.player_contacts;
CREATE POLICY "Organizer can read player contacts" ON public.player_contacts FOR SELECT TO authenticated
USING (public.has_sixer_role(ARRAY['super_admin','tournament_organizer']));
DROP POLICY IF EXISTS "Organizer can create player contacts" ON public.player_contacts;
CREATE POLICY "Organizer can create player contacts" ON public.player_contacts FOR INSERT TO authenticated
WITH CHECK (public.has_sixer_role(ARRAY['super_admin','tournament_organizer']));
DROP POLICY IF EXISTS "Organizer can update player contacts" ON public.player_contacts;
CREATE POLICY "Organizer can update player contacts" ON public.player_contacts FOR UPDATE TO authenticated
USING (public.has_sixer_role(ARRAY['super_admin','tournament_organizer']))
WITH CHECK (public.has_sixer_role(ARRAY['super_admin','tournament_organizer']));
DROP POLICY IF EXISTS "Organizer can delete player contacts" ON public.player_contacts;
CREATE POLICY "Organizer can delete player contacts" ON public.player_contacts FOR DELETE TO authenticated
USING (public.has_sixer_role(ARRAY['super_admin','tournament_organizer']));
INSERT INTO public.player_contacts(player_id, mobile_number)
SELECT id, mobile_number FROM public.players
WHERE mobile_number IS NOT NULL
ON CONFLICT (player_id) DO UPDATE SET mobile_number=EXCLUDED.mobile_number;
ALTER TABLE public.players DROP COLUMN IF EXISTS mobile_number;
