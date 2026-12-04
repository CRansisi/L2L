import { isServiceRequest, requireUser } from "../_shared/auth.ts";
import { handle, json } from "../_shared/error-handler.ts";
import { adminClient } from "../_shared/supabase.ts";
import { processJobs } from "../_shared/translation-queue.ts";

/** Drains the durable translation queue. Called by pg_cron (service key) and by
 *  signed-in clients after reconnecting. Claiming is concurrency-safe. */
Deno.serve(handle(async (req) => {
  if (!isServiceRequest(req)) await requireUser(req);
  const stats = await processJobs(adminClient(), isServiceRequest(req) ? 25 : 10);
  return json(stats);
}));
