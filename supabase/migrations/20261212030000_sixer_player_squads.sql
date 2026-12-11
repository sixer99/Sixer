-- Sixer shared player directory and team squad assignments.
-- Players are reusable; each team owns its squad assignment.
CREATE TABLE IF NOT EXISTS public.players (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  player_name text NOT NULL CHECK (length(trim(player_name)) > 0),
  photo_url text,
  mobile_number text,
  batting_style text CHECK (batting_style IN ('Left Hand','Right Hand')),
  bowling_style text CHECK (bowling_style IN ('Left Arm Fast','Left Arm Medium','Left Arm Spin','Right Arm Fast','Right Arm Medium','Right Arm Spin')),
  player_role text CHECK (player_role IN ('Batsman','Bowler','All-rounder','Wicket Keeper')),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE IF NOT EXISTS public.team_players (
  team_id uuid NOT NULL REFERENCES public.teams(id) ON DELETE CASCADE,
  player_id uuid NOT NULL REFERENCES public.players(id) ON DELETE CASCADE,
  added_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (team_id, player_id)
);
ALTER TABLE public.players ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.team_players ENABLE ROW LEVEL SECURITY;
GRANT SELECT ON public.players, public.team_players TO anon, authenticated;
GRANT INSERT, UPDATE, DELETE ON public.players, public.team_players TO authenticated;
DROP POLICY IF EXISTS "Public can view players" ON public.players;
CREATE POLICY "Public can view players" ON public.players FOR SELECT TO anon, authenticated USING (true);
DROP POLICY IF EXISTS "Organizer player creation" ON public.players;
CREATE POLICY "Organizer player creation" ON public.players FOR INSERT TO authenticated
WITH CHECK (public.has_sixer_role(ARRAY['super_admin','tournament_organizer']));
DROP POLICY IF EXISTS "Organizer player updates" ON public.players;
CREATE POLICY "Organizer player updates" ON public.players FOR UPDATE TO authenticated
USING (public.has_sixer_role(ARRAY['super_admin','tournament_organizer']))
WITH CHECK (public.has_sixer_role(ARRAY['super_admin','tournament_organizer']));
DROP POLICY IF EXISTS "Organizer player deletion" ON public.players;
CREATE POLICY "Organizer player deletion" ON public.players FOR DELETE TO authenticated
USING (public.has_sixer_role(ARRAY['super_admin','tournament_organizer']));
DROP POLICY IF EXISTS "Public can view team squads" ON public.team_players;
CREATE POLICY "Public can view team squads" ON public.team_players FOR SELECT TO anon, authenticated USING (true);
DROP POLICY IF EXISTS "Organizer can assign squad players" ON public.team_players;
CREATE POLICY "Organizer can assign squad players" ON public.team_players FOR INSERT TO authenticated
WITH CHECK (EXISTS (SELECT 1 FROM public.teams t WHERE t.id=team_id AND public.can_manage_sixer_tournament(t.tournament_id)));
DROP POLICY IF EXISTS "Organizer can update squad assignments" ON public.team_players;
CREATE POLICY "Organizer can update squad assignments" ON public.team_players FOR UPDATE TO authenticated
USING (EXISTS (SELECT 1 FROM public.teams t WHERE t.id=team_id AND public.can_manage_sixer_tournament(t.tournament_id)))
WITH CHECK (EXISTS (SELECT 1 FROM public.teams t WHERE t.id=team_id AND public.can_manage_sixer_tournament(t.tournament_id)));
DROP POLICY IF EXISTS "Organizer can remove squad players" ON public.team_players;
CREATE POLICY "Organizer can remove squad players" ON public.team_players FOR DELETE TO authenticated
USING (EXISTS (SELECT 1 FROM public.teams t WHERE t.id=team_id AND public.can_manage_sixer_tournament(t.tournament_id)));
CREATE INDEX IF NOT EXISTS team_players_player_id_idx ON public.team_players(player_id);
