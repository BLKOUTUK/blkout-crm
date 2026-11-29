-- 028_site_visits_bot_flag (29 Nov 2026)
-- site_visits logged every HTML request, people and crawlers alike: late-Nov news traffic peaked
-- 01-05 UK time across many articles at ~10 hits each (a crawler signature), so metrics.site_traffic
-- read ~2,300 "visits" a week against Plausible's 35 monthly visitors.
-- The loggers (news-blkout, events-calendar, blog/Voices) now classify each request on arrival and
-- store only a flag and a short reason. The user agent itself is still never stored.
-- Rows logged before this change are unclassified (is_bot NULL) and are left out of the view.

ALTER TABLE public.site_visits
  ADD COLUMN IF NOT EXISTS is_bot boolean,
  ADD COLUMN IF NOT EXISTS bot_reason text;

COMMENT ON COLUMN public.site_visits.is_bot IS 'true = crawler/tool by user agent, missing user agent, or no Accept-Language; false = likely a person; NULL = logged before 29 Nov 2026 (unclassified)';
COMMENT ON COLUMN public.site_visits.bot_reason IS 'why is_bot is true: ua:<token> | no-ua | no-lang';

-- People only. Same columns as before, so readers (launch-numbers.mjs) keep working.
CREATE OR REPLACE VIEW metrics.site_traffic AS
SELECT date_trunc('week', at)::date AS week_starting,
       site,
       COALESCE(utm_source, CASE WHEN referrer_host IS NULL THEN 'direct' ELSE 'referral:' || referrer_host END) AS source,
       utm_campaign,
       count(*) AS visits
  FROM public.site_visits
 WHERE is_bot IS FALSE
 GROUP BY 1, 2, 3, 4;

-- Bot volume, so the filter itself can be checked.
CREATE OR REPLACE VIEW metrics.site_traffic_bots AS
SELECT date_trunc('week', at)::date AS week_starting,
       site,
       split_part(bot_reason, ':', 1) AS reason,
       count(*) AS hits
  FROM public.site_visits
 WHERE is_bot IS TRUE
 GROUP BY 1, 2, 3;
