-- 030_gsc_settle_schedule (30 Nov 2026) — applied via SQL on 30 Nov 2026; recorded here.
-- Google Search Console joined the external collector (edge function metrics-snapshot v7, source "gsc":
-- discover.gsc_clicks + discover.gsc_impressions, read-only via BLKOUT's Internal OAuth app; secrets
-- GSC_OAUTH_CLIENT_ID/SECRET, GSC_REFRESH_TOKEN, GSC_SITE set by ~/tools/gsc/wizard-gsc-access.sh).
-- GSC lags 2–3 days, so metrics-monthly on the 1st under-counts the month's last days. This job re-reads
-- GSC alone on the 4th and upserts the settled figures.
SELECT cron.schedule('metrics-gsc-settle', '15 6 4 * *', $cmd$SELECT net.http_post(
  url := 'https://bgjengudzfickgomjqmz.supabase.co/functions/v1/metrics-snapshot',
  body := jsonb_build_object('period', to_char(date_trunc('month', now()) - interval '1 month', 'YYYY-MM'), 'only', jsonb_build_array('gsc')),
  headers := jsonb_build_object('Content-Type','application/json','x-collector-secret',(SELECT decrypted_secret FROM vault.decrypted_secrets WHERE name='metrics_collector_secret')),
  timeout_milliseconds := 30000)$cmd$);
