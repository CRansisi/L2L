import { requireUser } from "../_shared/auth.ts";
import { handle, HttpError, json } from "../_shared/error-handler.ts";
import { adminClient, userClient } from "../_shared/supabase.ts";
import { processJobs } from "../_shared/translation-queue.ts";

/** Lets a user re-queue a failed/uncertain translation they are allowed to read. */
Deno.serve(handle(async (req) => {
  const userId = await requireUser(req);
  const { translation_id } = (await req.json().catch(() => ({}))) ?? {};
  if (typeof translation_id !== "string") throw new HttpError(400, "invalid_request");

  // RLS decides whether this user may see the translation (membership + history).
  const { data: tr } = await userClient(req).from("message_translations")
    .select("id, message_id, message_revision, target_language, translation_style")
    .eq("id", translation_id).maybeSingle();
  if (!tr) throw new HttpError(404, "translation_not_found");

  const db = adminClient();
  const key = {
    message_id: tr.message_id,
    message_revision: tr.message_revision,
    target_language: tr.target_language,
    translation_style: tr.translation_style,
  };
  await db.from("message_translations").update({ translation_status: "pending" }).eq("id", tr.id);
  const { data: job } = await db.from("translation_jobs").select("id").match(key).maybeSingle();
  if (job) {
    await db.from("translation_jobs").update({
      status: "pending", attempts: 0, next_retry_at: null, locked_until: null, last_error_code: null,
    }).eq("id", job.id);
  } else {
    await db.from("translation_jobs").insert(key);
  }
  console.log("retry_requested", userId.slice(0, 8));
  // deno-lint-ignore no-explicit-any
  (globalThis as any).EdgeRuntime?.waitUntil(processJobs(db, 5).catch(() => null));
  return json({ queued: true });
}));
