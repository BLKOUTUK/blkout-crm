-- 029_discoverability_snapshot (29 Nov 2026)
-- Monthly AI-discoverability + search snapshot into metrics.snapshots (Rob, 29 Nov: "what about AI
-- discoverability and SEO?"; 9 Oct decision: AI-visibility tracking for a December baseline).
-- Source: public.site_visits, classified on arrival since 29 Nov 2026 (028). Months before that
-- are unclassified, so detail.coverage_from records when classified rows begin.
--   discover.ai_crawler_hits      AI crawlers reading us (training + answer engines), by crawler
--   discover.search_crawler_hits  search-engine crawlers, by crawler
--   discover.ai_assistant_visits  PEOPLE arriving from an AI assistant (the payoff signal), by source
--   discover.search_visits        PEOPLE arriving from a search engine, by engine
-- Google Search Console (impressions, clicks, queries) is NOT here yet: needs API read access.
-- Scheduled separately from metrics-monthly (06:05 on the 1st) so the existing collector is untouched.

CREATE OR REPLACE FUNCTION metrics.collect_discoverability(p_period text DEFAULT NULL::text)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  per  text := coalesce(p_period, to_char(date_trunc('month', now()) - interval '1 month', 'YYYY-MM'));
  p0   timestamptz; p1 timestamptz;
  src  text := 'metrics.collect_discoverability';
  n    int := 0;
  cov  timestamptz;
  ai_re     text := '^(gptbot|chatgpt|oai-search|claude|perplexity|ccbot|bytespider|amazonbot|meta-external|mistral|cohere)';
  search_re text := '^(googlebot|bingbot|duckduck|yandex|baidu|applebot)';
  airef_re  text := '(chatgpt\.com|chat\.openai\.com|perplexity\.ai|claude\.ai|gemini\.google\.com|copilot\.microsoft\.com|meta\.ai|you\.com|phind\.com)';
  sref_re   text := '(^|\.)(google\.(com|co\.[a-z]{2}|com\.[a-z]{2}|[a-z]{2})|bing\.com|duckduckgo\.com|yahoo\.com|ecosia\.org|search\.brave\.com|startpage\.com)$';
  v numeric; d jsonb;
BEGIN
  p0 := to_date(per || '-01', 'YYYY-MM-DD'); p1 := p0 + interval '1 month';
  SELECT min(at) INTO cov FROM public.site_visits WHERE at >= p0 AND at < p1 AND is_bot IS NOT NULL;
  IF cov IS NULL THEN
    -- No classified rows this month: a gap, never a zero.
    PERFORM public.metrics_snapshot_put(per, 'discover.ai_crawler_hits', NULL, jsonb_build_object('reason','no classified site_visits rows this month (classification began 29 Nov 2026)'), src, 'absent'); n := n + 1;
    RETURN n;
  END IF;

  SELECT coalesce(jsonb_object_agg(k, c), '{}'::jsonb) INTO d FROM (
    SELECT split_part(bot_reason, ':', 2) AS k, count(*) AS c FROM public.site_visits
     WHERE at >= p0 AND at < p1 AND is_bot AND split_part(bot_reason, ':', 2) ~ ai_re GROUP BY 1) x;
  SELECT coalesce(sum(c_txt::int), 0) INTO v FROM jsonb_each_text(d) AS e(k, c_txt);
  PERFORM public.metrics_snapshot_put(per, 'discover.ai_crawler_hits', v, jsonb_build_object('by_crawler', d, 'coverage_from', cov), src); n := n + 1;

  SELECT coalesce(jsonb_object_agg(k, c), '{}'::jsonb) INTO d FROM (
    SELECT split_part(bot_reason, ':', 2) AS k, count(*) AS c FROM public.site_visits
     WHERE at >= p0 AND at < p1 AND is_bot AND split_part(bot_reason, ':', 2) ~ search_re GROUP BY 1) x;
  SELECT coalesce(sum(c_txt::int), 0) INTO v FROM jsonb_each_text(d) AS e(k, c_txt);
  PERFORM public.metrics_snapshot_put(per, 'discover.search_crawler_hits', v, jsonb_build_object('by_crawler', d, 'coverage_from', cov), src); n := n + 1;

  SELECT coalesce(jsonb_object_agg(k, c), '{}'::jsonb) INTO d FROM (
    SELECT referrer_host AS k, count(*) AS c FROM public.site_visits
     WHERE at >= p0 AND at < p1 AND is_bot IS FALSE AND referrer_host ~* airef_re GROUP BY 1) x;
  SELECT coalesce(sum(c_txt::int), 0) INTO v FROM jsonb_each_text(d) AS e(k, c_txt);
  PERFORM public.metrics_snapshot_put(per, 'discover.ai_assistant_visits', v, jsonb_build_object('by_source', d, 'coverage_from', cov, 'people_only', true), src); n := n + 1;

  SELECT coalesce(jsonb_object_agg(k, c), '{}'::jsonb) INTO d FROM (
    SELECT referrer_host AS k, count(*) AS c FROM public.site_visits
     WHERE at >= p0 AND at < p1 AND is_bot IS FALSE AND referrer_host ~* sref_re GROUP BY 1) x;
  SELECT coalesce(sum(c_txt::int), 0) INTO v FROM jsonb_each_text(d) AS e(k, c_txt);
  PERFORM public.metrics_snapshot_put(per, 'discover.search_visits', v, jsonb_build_object('by_engine', d, 'coverage_from', cov, 'people_only', true), src); n := n + 1;

  RETURN n;
EXCEPTION WHEN OTHERS THEN
  PERFORM public.metrics_snapshot_put(per, 'discover.collect', NULL, jsonb_build_object('error', SQLERRM, 'rows_before_error', n), src, 'failed');
  PERFORM metrics.telegram('Metrics ' || per || ': discoverability collection FAILED after ' || n || ' rows — ' || SQLERRM);
  RETURN -1;
END $function$;

SELECT cron.schedule('metrics-discoverability', '5 6 1 * *', 'SELECT metrics.collect_discoverability()');
