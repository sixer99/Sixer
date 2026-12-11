-- Track whether a scoring event consumes a legal ball. Retired dismissals can be
-- recorded as wicket events without advancing the over count.
ALTER TABLE public.match_ball_events
  ADD COLUMN IF NOT EXISTS counts_as_legal_ball boolean NOT NULL DEFAULT true;
UPDATE public.match_ball_events
SET counts_as_legal_ball = NOT (extra_type IN ('wide','no_ball'))
WHERE counts_as_legal_ball IS DISTINCT FROM NOT (extra_type IN ('wide','no_ball'));
