-- 031_retire_being_met.sql — 2 Dec 2026
-- Rob retired the "being met" measure (29 Oct 2026) and asked for it to be removed (2 Dec 2026).
-- Removes every being_met_* object. KEEPS first_gestures, its triggers, acknowledge-gesture and
-- course2_config: that is the live receipt system (membership sign-up auto-email, v6 1 Dec 2026).
-- Full archive of every dropped definition + data:
--   ~/blkout/projects/analytics/docs/being-met-archive-2026-12-02/being-met-archive.json
-- Edge function sources: this repo's history (45ca683, bf94172).
-- Already done earlier the same day: cron.unschedule('being-met-newsletter-sync'), ('being-met-newsletter-followup').

BEGIN;

-- 1. The two functions that read metrics.being_met_live, rewritten without it.
--    collect_internal stops writing gestures.met / .landed / .median_hours_to_met_90d;
--    gestures.total / .last_30d / .acknowledged now come straight from first_gestures.
CREATE OR REPLACE FUNCTION metrics.collect_internal(p_period text DEFAULT NULL::text)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  per   text := coalesce(p_period, to_char(date_trunc('month', now()) - interval '1 month', 'YYYY-MM'));
  p0    timestamptz; p1 timestamptz;
  src   text := 'metrics.collect_internal';
  n     int := 0;
  fs record; tc record; nv record; r record;
  c1 int; c2 int; c3 int; c4 int;
BEGIN
  p0 := to_date(per || '-01', 'YYYY-MM-DD'); p1 := p0 + interval '1 month';

  SELECT * INTO fs FROM metrics.first_gestures_summary;
  PERFORM public.metrics_snapshot_put(per, 'gestures.total', fs.total_rows, jsonb_build_object('origin','metrics.first_gestures_summary','latest_gesture_at',fs.latest_gesture_at), src); n := n + 1;
  PERFORM public.metrics_snapshot_put(per, 'gestures.live', fs.live, jsonb_build_object('origin','metrics.first_gestures_summary','definition','status IS NULL'), src); n := n + 1;
  SELECT count(*) INTO c1 FROM public.first_gestures WHERE occurred_at > now() - interval '30 days';
  PERFORM public.metrics_snapshot_put(per, 'gestures.last_30d', c1, jsonb_build_object('origin','first_gestures occurred_at in last 30 days'), src); n := n + 1;
  SELECT count(*) INTO c1 FROM public.first_gestures WHERE status IS NULL AND acknowledged_at IS NOT NULL;
  PERFORM public.metrics_snapshot_put(per, 'gestures.acknowledged', c1, jsonb_build_object('origin','first_gestures status IS NULL AND acknowledged_at IS NOT NULL (receipts sent)'), src); n := n + 1;
  SELECT count(*) INTO c1 FROM public.first_gestures WHERE occurred_at >= p0 AND occurred_at < p1;
  PERFORM public.metrics_snapshot_put(per, 'gestures.in_month', c1, jsonb_build_object('origin','first_gestures occurred_at within period'), src); n := n + 1;

  FOR r IN SELECT * FROM metrics.event_interest_by_event LOOP
    PERFORM public.metrics_snapshot_put(per, 'events.interest.' || r.event_slug, r.signups, jsonb_build_object('origin','metrics.event_interest_by_event','could_help_organise',r.could_help_organise,'first',r.first_signup_at::date,'last',r.latest_signup_at::date), src); n := n + 1;
  END LOOP;
  SELECT coalesce(sum(rsvps), 0) INTO c1 FROM metrics.event_rsvps_by_event;
  PERFORM public.metrics_snapshot_put(per, 'events.rsvps', c1, jsonb_build_object('origin','metrics.event_rsvps_by_event'), src); n := n + 1;
  SELECT count(*), count(*) FILTER (WHERE status = 'approved'), count(*) FILTER (WHERE status = 'approved' AND date >= current_date) INTO c1, c2, c3 FROM public.events;
  PERFORM public.metrics_snapshot_put(per, 'events.rows', c1, jsonb_build_object('origin','events','approved',c2), src); n := n + 1;
  PERFORM public.metrics_snapshot_put(per, 'events.approved', c2, jsonb_build_object('origin','events'), src); n := n + 1;
  PERFORM public.metrics_snapshot_put(per, 'events.upcoming_approved', c3, jsonb_build_object('origin','events date >= current_date'), src); n := n + 1;
  SELECT count(*), count(*) FILTER (WHERE status = 'approved') INTO c1, c2 FROM public.events WHERE created_at >= p0 AND created_at < p1;
  PERFORM public.metrics_snapshot_put(per, 'events.added_month', c1, jsonb_build_object('origin','events created_at within period','approved',c2), src); n := n + 1;

  SELECT count(*), count(*) FILTER (WHERE status = 'published') INTO c1, c2 FROM public.news_articles;
  PERFORM public.metrics_snapshot_put(per, 'news.articles', c1, jsonb_build_object('origin','news_articles'), src); n := n + 1;
  PERFORM public.metrics_snapshot_put(per, 'news.published', c2, jsonb_build_object('origin','news_articles status=published'), src); n := n + 1;
  SELECT count(*) INTO c1 FROM public.news_articles WHERE created_at >= p0 AND created_at < p1;
  PERFORM public.metrics_snapshot_put(per, 'news.added_month', c1, jsonb_build_object('origin','news_articles created_at within period'), src); n := n + 1;
  SELECT * INTO nv FROM metrics.news_voting_current LIMIT 1;
  IF FOUND THEN
    PERFORM public.metrics_snapshot_put(per, 'news.voting.articles', nv.articles_in_period, jsonb_build_object('origin','metrics.news_voting_current','period_number',nv.period_number,'window',nv.start_date || '..' || nv.end_date), src); n := n + 1;
    PERFORM public.metrics_snapshot_put(per, 'news.voting.votes', nv.votes_ledger, jsonb_build_object('origin','metrics.news_voting_current','period_number',nv.period_number), src); n := n + 1;
  ELSE
    PERFORM public.metrics_snapshot_put(per, 'news.voting.articles', NULL, jsonb_build_object('note','no active voting period at collection'), src, 'absent'); n := n + 1;
  END IF;

  SELECT count(*) INTO c1 FROM public.newsletter_editions;
  PERFORM public.metrics_snapshot_put(per, 'newsletter.editions', c1, jsonb_build_object('origin','newsletter_editions'), src); n := n + 1;
  SELECT coalesce(sum(members), 0) INTO c1 FROM metrics.memberships_by_tier;
  PERFORM public.metrics_snapshot_put(per, 'memberships.total', c1, jsonb_build_object('origin','metrics.memberships_by_tier','by_tier',(SELECT coalesce(jsonb_object_agg(tier || '/' || status, members), '{}'::jsonb) FROM metrics.memberships_by_tier)), src); n := n + 1;

  SELECT * INTO tc FROM metrics.tool_subscriptions_cost;
  PERFORM public.metrics_snapshot_put(per, 'tools.active', tc.active_subscriptions, jsonb_build_object('origin','metrics.tool_subscriptions_cost','latest_invoice_seen',tc.latest_invoice_seen), src); n := n + 1;
  PERFORM public.metrics_snapshot_put(per, 'tools.monthly_cost_gbp', tc.monthly_cost_gbp, jsonb_build_object('origin','metrics.tool_subscriptions_cost'), src); n := n + 1;
  PERFORM public.metrics_snapshot_put(per, 'tools.annual_plans_gbp', tc.annual_cost_gbp, jsonb_build_object('origin','metrics.tool_subscriptions_cost'), src); n := n + 1;
  FOR r IN SELECT stage, count(*) AS n_, coalesce(sum(amount_requested), 0) AS req FROM metrics.grant_pipeline_live GROUP BY stage LOOP
    PERFORM public.metrics_snapshot_put(per, 'grants.' || r.stage, r.n_, jsonb_build_object('origin','metrics.grant_pipeline_live','requested_gbp',r.req), src); n := n + 1;
  END LOOP;
  RETURN n;
EXCEPTION WHEN OTHERS THEN
  PERFORM public.metrics_snapshot_put(per, 'internal.collect', NULL, jsonb_build_object('error', SQLERRM, 'rows_before_error', n), src, 'failed');
  PERFORM metrics.telegram('Metrics ' || per || ': internal collection FAILED after ' || n || ' rows — ' || SQLERRM);
  RETURN -1;
END $function$;

CREATE OR REPLACE FUNCTION public.admin_dashboard_snapshot()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'metrics', 'pg_temp'
AS $function$
  SELECT jsonb_build_object(
    'open_loops', (
      SELECT coalesce(jsonb_agg(
               jsonb_build_object(
                 'id',             l.id,
                 'person_ref',     l.person_ref,
                 'person_name',    l.person_name,
                 'surface',        l.surface,
                 'gesture',        l.gesture,
                 'met_on',         l.met_on,
                 'days_since_met', l.days_since_met,
                 'notes',          l.notes
               ) ORDER BY l.met_on ASC), '[]'::jsonb)
      FROM public.open_loops l),

    'first_gestures', (
      SELECT jsonb_build_object(
               'total_rows',                f.total_rows,
               'live',                      f.live,
               'met',                       f.met,
               'acknowledged_awaiting_met', f.acknowledged_awaiting_met,
               'latest_gesture_at',         f.latest_gesture_at)
      FROM metrics.first_gestures_summary f),

    'grant_pipeline', (
      SELECT coalesce(jsonb_agg(
               jsonb_build_object(
                 'grant_name',        g.grant_name,
                 'grant_program',     g.grant_program,
                 'stage',             g.stage::text,
                 'amount_requested',  g.amount_requested,
                 'amount_awarded',    g.amount_awarded,
                 'deadline',          g.deadline,
                 'submitted_at',      g.submitted_at,
                 'decision_expected', g.decision_expected,
                 'updated_at',        g.updated_at
               ) ORDER BY g.deadline ASC NULLS LAST), '[]'::jsonb)
      FROM public.grant_pipeline g),

    'memberships_by_tier', (
      SELECT coalesce(jsonb_agg(
               jsonb_build_object('tier', m.tier, 'status', m.status, 'members', m.members)
               ORDER BY m.tier, m.status), '[]'::jsonb)
      FROM metrics.memberships_by_tier m),

    'generated_at', now()
  )
$function$;

-- 2. The unmet alarm and its (paused) weekly job.
SELECT cron.unschedule('metrics-alarm-weekly') WHERE EXISTS (SELECT 1 FROM cron.job WHERE jobname = 'metrics-alarm-weekly');
DROP FUNCTION metrics.alarm_unmet();

-- 3. Newsletter / Hub door plumbing.
DROP FUNCTION metrics.being_met_newsletter_sync();
DROP FUNCTION metrics.being_met_newsletter_followup();
DROP FUNCTION public.being_met_record_external(text, text, text, text, text, text, timestamp with time zone, text, timestamp with time zone, text, jsonb);

-- 4. The measure's views (dependents first) and its tables.
DROP VIEW metrics.being_met_coverage;
DROP VIEW metrics.being_met_kept;
DROP VIEW metrics.being_met_misses;
DROP VIEW metrics.being_met_rows;
DROP VIEW metrics.being_met_live;
DROP TABLE public.being_met_away;
DROP TABLE public.being_met_doors;
DROP TABLE public.being_met_config;

COMMIT;
