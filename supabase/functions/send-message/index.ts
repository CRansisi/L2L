import { requireUser } from "../_shared/auth.ts";
import { handle, HttpError, json, rpcError } from "../_shared/error-handler.ts";
import { notifyRecipients } from "../_shared/firebase.ts";
import { adminClient, userClient } from "../_shared/supabase.ts";
import { processJobs } from "../_shared/translation-queue.ts";

/** Saves the original message FIRST (via the RLS-checked, idempotent RPC), then
 *  returns immediately. Translation and push run in the background and can never
 *  block or lose the message. */
Deno.serve(handle(async (req) => {
  await requireUser(req);
  const body = await req.json().catch(() => null);
  const { conversation_id, client_message_id, text, reply_to_message_id } = body ?? {};
  if (typeof conversation_id !== "string" || typeof client_message_id !== "string" || typeof text !== "string") {
    throw new HttpError(400, "invalid_request");
  }

  const { data, error } = await userClient(req).rpc("send_message", {
    p_conversation_id: conversation_id,
    p_client_message_id: client_message_id,
    p_text: text,
    p_reply_to: reply_to_message_id ?? null,
  });
  if (error) throw rpcError(error.message);

  const db = adminClient();
  const background = (async () => {
    try { await notifyRecipients(db, data); } catch { /* push is best-effort */ }
    try { await processJobs(db); } catch { /* jobs are durable; cron retries */ }
  })();
  // deno-lint-ignore no-explicit-any
  (globalThis as any).EdgeRuntime?.waitUntil(background);

  return json({ message: data });
}));
