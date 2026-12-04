-- Run ONCE in the Supabase SQL editor after deploying the functions.
-- Drains the durable translation queue every minute so jobs survive restarts,
-- Gemini outages and missed client calls.
--
-- 1) Store secrets in Vault (replace the placeholders; do not commit real values):
--    select vault.create_secret('https://<project-ref>.supabase.co', 'project_url');
--    select vault.create_secret('<service-role-key>', 'service_role_key');
-- 2) Enable the extensions (Dashboard > Database > Extensions): pg_cron, pg_net.

select cron.schedule(
  'l2l-process-translation-jobs',
  '* * * * *',
  $$
  select net.http_post(
    url := (select decrypted_secret from vault.decrypted_secrets where name = 'project_url')
           || '/functions/v1/process-translation-jobs',
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'Authorization', 'Bearer ' ||
        (select decrypted_secret from vault.decrypted_secrets where name = 'service_role_key')),
    body := '{}'::jsonb,
    timeout_milliseconds := 55000
  );
  $$
);
