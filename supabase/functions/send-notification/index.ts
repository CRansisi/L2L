import { isServiceRequest } from "../_shared/auth.ts";
import { handle, HttpError, json } from "../_shared/error-handler.ts";
import { notifyRecipients } from "../_shared/firebase.ts";
import { adminClient } from "../_shared/supabase.ts";

/** Internal: push notification for an existing message (service-role only). */
Deno.serve(handle(async (req) => {
  if (!isServiceRequest(req)) throw new HttpError(403, "forbidden");
  const { message_id } = (await req.json().catch(() => ({}))) ?? {};
  if (typeof message_id !== "string") throw new HttpError(400, "invalid_request");
  const db = adminClient();
  const { data: message } = await db.from("messages")
    .select("id, conversation_id, sender_id, original_text").eq("id", message_id).maybeSingle();
  if (!message) throw new HttpError(404, "message_not_found");
  await notifyRecipients(db, message);
  return json({ ok: true });
}));
