UPDATE public.matches m
SET super_over_first_batting_team_id = (
  SELECT e.batting_team_id
  FROM public.match_ball_events e
  WHERE e.match_id=m.id AND e.is_super_over=true AND e.innings_number=5
  ORDER BY e.created_at ASC
  LIMIT 1
)
WHERE m.current_is_super_over=true AND m.super_over_first_batting_team_id IS NULL;
