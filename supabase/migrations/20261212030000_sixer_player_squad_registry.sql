-- Sixer shared player registry and per-team squad membership.
-- Public match views can read player profiles and squad membership, but phone
-- numbers live in a separate table that is only accessible to management roles.

CREATE TABLE IF NOT EXISTS public.players (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  created_by uuid NOT NULL DEFAULT auth.uid() REFERENCES auth.users(id) ON DELETE CASCADE,
  name text NOT NULL CHECK (length(trim(name)) > 0),
  photo_url text,
  batting_style text NOT NULL CHECK (batting_style IN ('Left Hand', 'Right Hand')),
  bowling_style text NOT NULL CHECK (bowling_style IN (
    'Left Arm Fast', 'Left Arm Medium', 'Left Arm Spin',
    'Right Arm Fast', 'Right Arm Medium', 'Right Arm Spin'
  )),
  role text NOT NULL CHECK (role IN ('Batsman', 'Bowler', 'All-rounder', 'Wicket Keeper')),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.player_private_contacts (
  player_id uuid PRIMARY KEY REFERENCES public.players(id) ON DELETE CASCADE,
  mobile_number text,
  updated_by uuid NOT NULL DEFAULT auth.uid() REFERENCES auth.users(id) ON DELETE CASCADE,
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.team_players (
  team_id uuid NOT NULL REFERENCES public.teams(id) ON DELETE CASCADE,
  player_id uuid NOT NULL REFERENCES public.players(id) ON DELETE CASCADE,
  is_captain boolean NOT NULL DEFAULT false,
  is_wicketkeeper boolean NOT NULL DEFAULT false,
  jersey_number text,
  created_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (team_id, player_id)
);

CREATE UNIQUE INDEX IF NOT EXISTS team_players_one_captain_idx
  ON public.team_players(team_id) WHERE is_captain;
CREATE UNIQUE INDEX IF NOT EXISTS team_players_one_wicketkeeper_idx
  ON public.team_players(team_id) WHERE is_wicketkeeper;
CREATE INDEX IF NOT EXISTS team_players_player_id_idx
  ON public.team_players(player_id);
CREATE INDEX IF NOT EXISTS players_name_idx
  ON public.players(name);

ALTER TABLE public.players ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.player_private_contacts ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.team_players ENABLE ROW LEVEL SECURITY;

GRANT SELECT ON public.players TO anon, authenticated;
GRANT INSERT, UPDATE, DELETE ON public.players TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.player_private_contacts TO authenticated;
GRANT SELECT ON public.team_players TO anon, authenticated;
GRANT INSERT, UPDATE, DELETE ON public.team_players TO authenticated;

DROP POLICY IF EXISTS "Public can view player profiles" ON public.players;
CREATE POLICY "Public can view player profiles"
  ON public.players FOR SELECT TO anon, authenticated USING (true);

DROP POLICY IF EXISTS "Organizers manage shared player registry" ON public.players;
CREATE POLICY "Organizers manage shared player registry"
  ON public.players FOR ALL TO authenticated
  USING (public.has_sixer_role(ARRAY['super_admin','tournament_organizer']))
  WITH CHECK (public.has_sixer_role(ARRAY['super_admin','tournament_organizer']));

DROP POLICY IF EXISTS "Organizers manage private player contacts" ON public.player_private_contacts;
CREATE POLICY "Organizers manage private player contacts"
  ON public.player_private_contacts FOR ALL TO authenticated
  USING (public.has_sixer_role(ARRAY['super_admin','tournament_organizer']))
  WITH CHECK (public.has_sixer_role(ARRAY['super_admin','tournament_organizer']));

DROP POLICY IF EXISTS "Public can view team squads" ON public.team_players;
CREATE POLICY "Public can view team squads"
  ON public.team_players FOR SELECT TO anon, authenticated USING (true);

DROP POLICY IF EXISTS "Organizers manage team squads" ON public.team_players;
CREATE POLICY "Organizers manage team squads"
  ON public.team_players FOR ALL TO authenticated
  USING (EXISTS (
    SELECT 1 FROM public.teams t
    WHERE t.id = team_players.team_id
      AND public.can_manage_sixer_tournament(t.tournament_id)
  ))
  WITH CHECK (EXISTS (
    SELECT 1 FROM public.teams t
    WHERE t.id = team_players.team_id
      AND public.can_manage_sixer_tournament(t.tournament_id)
  ));
