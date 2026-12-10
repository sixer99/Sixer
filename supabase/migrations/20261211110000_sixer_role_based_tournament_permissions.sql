-- Sixer RBAC foundation: role-gated tournament operations and public read access.
CREATE TABLE IF NOT EXISTS public.tournament_memberships (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  tournament_id uuid NOT NULL REFERENCES public.tournaments(id) ON DELETE CASCADE,
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  role text NOT NULL CHECK (role IN ('tournament_organizer','scorer')),
  assigned_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  assigned_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (tournament_id, user_id)
);
ALTER TABLE public.tournament_memberships ENABLE ROW LEVEL SECURITY;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.tournament_memberships TO authenticated;

CREATE OR REPLACE FUNCTION public.has_sixer_role(required_roles text[])
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
 SELECT EXISTS (SELECT 1 FROM public.user_roles ur WHERE ur.user_id=auth.uid() AND ur.role = ANY(required_roles));
$$;
REVOKE EXECUTE ON FUNCTION public.has_sixer_role(text[]) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.has_sixer_role(text[]) TO authenticated;

CREATE OR REPLACE FUNCTION public.can_manage_sixer_tournament(target_tournament uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
 SELECT public.has_sixer_role(ARRAY['super_admin','tournament_organizer'])
 AND (
   public.has_sixer_role(ARRAY['super_admin'])
   OR EXISTS (SELECT 1 FROM public.tournaments t WHERE t.id=target_tournament AND t.user_id=auth.uid())
   OR EXISTS (SELECT 1 FROM public.tournament_memberships tm WHERE tm.tournament_id=target_tournament AND tm.user_id=auth.uid() AND tm.role='tournament_organizer')
 );
$$;
REVOKE EXECUTE ON FUNCTION public.can_manage_sixer_tournament(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.can_manage_sixer_tournament(uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.can_score_sixer_tournament(target_tournament uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
 SELECT public.has_sixer_role(ARRAY['super_admin','scorer','tournament_organizer'])
 AND (
   public.has_sixer_role(ARRAY['super_admin'])
   OR EXISTS (SELECT 1 FROM public.tournaments t WHERE t.id=target_tournament AND t.user_id=auth.uid() AND public.has_sixer_role(ARRAY['tournament_organizer']))
   OR EXISTS (SELECT 1 FROM public.tournament_memberships tm WHERE tm.tournament_id=target_tournament AND tm.user_id=auth.uid() AND tm.role IN ('scorer','tournament_organizer'))
 );
$$;
REVOKE EXECUTE ON FUNCTION public.can_score_sixer_tournament(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.can_score_sixer_tournament(uuid) TO authenticated;

DROP POLICY IF EXISTS "Users manage their own tournaments" ON public.tournaments;
CREATE POLICY "Public can view tournaments" ON public.tournaments FOR SELECT TO anon, authenticated USING (true);
CREATE POLICY "Role authorized tournament creation" ON public.tournaments FOR INSERT TO authenticated
WITH CHECK (user_id=auth.uid() AND public.has_sixer_role(ARRAY['super_admin','tournament_organizer']));
CREATE POLICY "Authorized tournament management" ON public.tournaments FOR UPDATE TO authenticated
USING (public.can_manage_sixer_tournament(id)) WITH CHECK (public.can_manage_sixer_tournament(id));
CREATE POLICY "Authorized tournament deletion" ON public.tournaments FOR DELETE TO authenticated
USING (public.can_manage_sixer_tournament(id));

DROP POLICY IF EXISTS "Users manage teams in their tournaments" ON public.teams;
CREATE POLICY "Public can view teams" ON public.teams FOR SELECT TO anon, authenticated USING (true);
CREATE POLICY "Authorized team creation" ON public.teams FOR INSERT TO authenticated WITH CHECK (public.can_manage_sixer_tournament(tournament_id));
CREATE POLICY "Authorized team updates" ON public.teams FOR UPDATE TO authenticated USING (public.can_manage_sixer_tournament(tournament_id)) WITH CHECK (public.can_manage_sixer_tournament(tournament_id));
CREATE POLICY "Authorized team deletion" ON public.teams FOR DELETE TO authenticated USING (public.can_manage_sixer_tournament(tournament_id));

DROP POLICY IF EXISTS "Users manage groups in their tournaments" ON public.tournament_groups;
CREATE POLICY "Public can view groups" ON public.tournament_groups FOR SELECT TO anon, authenticated USING (true);
CREATE POLICY "Authorized group creation" ON public.tournament_groups FOR INSERT TO authenticated WITH CHECK (public.can_manage_sixer_tournament(tournament_id));
CREATE POLICY "Authorized group updates" ON public.tournament_groups FOR UPDATE TO authenticated USING (public.can_manage_sixer_tournament(tournament_id)) WITH CHECK (public.can_manage_sixer_tournament(tournament_id));
CREATE POLICY "Authorized group deletion" ON public.tournament_groups FOR DELETE TO authenticated USING (public.can_manage_sixer_tournament(tournament_id));

DROP POLICY IF EXISTS "Users manage group team membership" ON public.group_team_members;
CREATE POLICY "Public can view group team membership" ON public.group_team_members FOR SELECT TO anon, authenticated USING (true);
CREATE POLICY "Authorized group team membership management" ON public.group_team_members FOR ALL TO authenticated
USING (EXISTS (SELECT 1 FROM public.tournament_groups g WHERE g.id=group_id AND public.can_manage_sixer_tournament(g.tournament_id)))
WITH CHECK (EXISTS (SELECT 1 FROM public.tournament_groups g WHERE g.id=group_id AND public.can_manage_sixer_tournament(g.tournament_id)));

DROP POLICY IF EXISTS "Users manage their own matches" ON public.matches;
CREATE POLICY "Public can view matches" ON public.matches FOR SELECT TO anon, authenticated USING (true);
CREATE POLICY "Authorized match creation" ON public.matches FOR INSERT TO authenticated
WITH CHECK (user_id=auth.uid() AND public.can_score_sixer_tournament(tournament_id));
CREATE POLICY "Authorized match updates" ON public.matches FOR UPDATE TO authenticated
USING (public.can_score_sixer_tournament(tournament_id)) WITH CHECK (public.can_score_sixer_tournament(tournament_id));
CREATE POLICY "Authorized match deletion" ON public.matches FOR DELETE TO authenticated
USING (public.can_manage_sixer_tournament(tournament_id));

DROP POLICY IF EXISTS "Users manage ball events in their matches" ON public.match_ball_events;
CREATE POLICY "Public can view ball events" ON public.match_ball_events FOR SELECT TO anon, authenticated USING (true);
CREATE POLICY "Authorized scoring event creation" ON public.match_ball_events FOR INSERT TO authenticated
WITH CHECK (EXISTS (SELECT 1 FROM public.matches m WHERE m.id=match_id AND public.can_score_sixer_tournament(m.tournament_id)));
CREATE POLICY "Authorized scoring event updates" ON public.match_ball_events FOR UPDATE TO authenticated
USING (EXISTS (SELECT 1 FROM public.matches m WHERE m.id=match_id AND public.can_score_sixer_tournament(m.tournament_id)))
WITH CHECK (EXISTS (SELECT 1 FROM public.matches m WHERE m.id=match_id AND public.can_score_sixer_tournament(m.tournament_id)));
CREATE POLICY "Authorized scoring event deletion" ON public.match_ball_events FOR DELETE TO authenticated
USING (EXISTS (SELECT 1 FROM public.matches m WHERE m.id=match_id AND public.can_score_sixer_tournament(m.tournament_id)));

DROP POLICY IF EXISTS "Super admins manage user roles" ON public.user_roles;
CREATE POLICY "Super admins manage user roles" ON public.user_roles FOR ALL TO authenticated
USING (public.has_sixer_role(ARRAY['super_admin'])) WITH CHECK (public.has_sixer_role(ARRAY['super_admin']));

CREATE POLICY "Super admins manage tournament memberships" ON public.tournament_memberships FOR ALL TO authenticated
USING (public.has_sixer_role(ARRAY['super_admin'])) WITH CHECK (public.has_sixer_role(ARRAY['super_admin']));
CREATE POLICY "Members read their tournament memberships" ON public.tournament_memberships FOR SELECT TO authenticated
USING (user_id=auth.uid() OR public.can_manage_sixer_tournament(tournament_id) OR public.has_sixer_role(ARRAY['scorer']));
