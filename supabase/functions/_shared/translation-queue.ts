import { SupabaseClient } from "npm:@supabase/supabase-js@2";
import { retrieveContext } from "./context-retrieval.ts";
import { retrieveExpressions } from "./expression-retrieval.ts";
import { GeminiError, geminiModel, translateWithGemini } from "./gemini.ts";
import { detectLanguage } from "./language-detection.ts";
import { routeMessage } from "./model-router.ts";
import { normalizeText, sha256Hex } from "./normalize.ts";
import { validateTranslation } from "./translation-validation.ts";

export const PIPELINE_VERSION = "l2l-pipeline-1";
const MAX_ATTEMPTS = Number(Deno.env.get("TRANSLATION_MAX_ATTEMPTS") ?? 5);

interface Job {
  id: string;
  message_id: string;
  message_revision: number;
  target_language: string;
  translation_style: string;
  attempts: number;
}

/** Exponential backoff: 5s, 10s, 20s ... capped at 15 minutes. */
const backoffSeconds = (attempts: number) => Math.min(5 * 2 ** Math.max(attempts - 1, 0), 900);

async function failOrRetry(db: SupabaseClient, job: Job, code: string, retryable: boolean) {
  const final = !retryable || job.attempts >= MAX_ATTEMPTS;
  const key = {
    message_id: job.message_id,
    message_revision: job.message_revision,
    target_language: job.target_language,
    translation_style: job.translation_style,
  };
  if (final) {
    await db.from("translation_jobs")
      .update({ status: "failed", last_error_code: code, locked_until: null })
      .eq("id", job.id);
    await db.from("message_translations").update({ translation_status: "failed" }).match(key);
  } else {
    await db.from("translation_jobs").update({
      status: "pending",
      last_error_code: code,
      locked_until: null,
      next_retry_at: new Date(Date.now() + backoffSeconds(job.attempts) * 1000).toISOString(),
    }).eq("id", job.id);
  }
}

async function processJob(db: SupabaseClient, job: Job): Promise<"done" | "retry" | "failed" | "skipped"> {
  const started = Date.now();
  const key = {
    message_id: job.message_id,
    message_revision: job.message_revision,
    target_language: job.target_language,
    translation_style: job.translation_style,
  };

  const { data: message } = await db.from("messages")
    .select("id, conversation_id, original_text, conversation_sequence, reply_to_message_id, revision, deleted_at, detected_language, created_at")
    .eq("id", job.message_id).maybeSingle();

  // Stale (edited/deleted) message or client-side E2EE ciphertext: never translate on server.
  if (
    !message ||
    message.deleted_at ||
    message.revision !== job.message_revision ||
    message.original_text.startsWith("e2ee:v1:")
  ) {
    await db.from("translation_jobs").update({ status: "completed", locked_until: null }).eq("id", job.id);
    return "skipped";
  }

  await db.from("message_translations").update({ translation_status: "processing" }).match(key);

  const detection = detectLanguage(message.original_text);
  if (!message.detected_language && detection.language !== "unknown") {
    await db.from("messages").update({ detected_language: detection.language }).eq("id", message.id);
  }

  const saveTranslation = async (
    fields: Record<string, unknown>,
    meta: Record<string, unknown>,
  ) => {
    const { data: row } = await db.from("message_translations")
      .update({
        translation_status: "completed",
        pipeline_version: PIPELINE_VERSION,
        ...fields,
      })
      .match(key).select("id").maybeSingle();
    if (row) {
      await db.from("translation_processing_metadata").insert({
        translation_id: row.id,
        detected_source_language: detection.language,
        processing_latency_ms: Date.now() - started,
        ...meta,
      });
    }
    await db.from("translation_jobs")
      .update({ status: "completed", locked_until: null, last_error_code: null })
      .eq("id", job.id);
  };

  // Pure emoji/numbers/punctuation or same-language non-code-mixed text: no AI call needed.
  const hasLetters = /[A-Za-z\u0D80-\u0DFF\u0B80-\u0BFF]/.test(message.original_text);
  if (!hasLetters || (detection.language === job.target_language && !detection.codeMixed)) {
    await saveTranslation(
      { translated_text: message.original_text, normalized_text: normalizeText(message.original_text), model_identifier: "passthrough" },
      { processing_route: "passthrough", validation_status: "not_applicable" },
    );
    return "done";
  }

  try {
    const routed = await routeMessage(message.original_text, detection);
    const context = await retrieveContext(db, message);
    const expressions = await retrieveExpressions(
      db,
      [message.original_text, routed.model?.normalized_text ?? ""].join(" "),
    );
    const contextHash = await sha256Hex(
      JSON.stringify({ c: context.map((m) => [m.id, m.text]), e: expressions.map((e) => e.id) }),
    );

    const baseInput = {
      original_text: message.original_text,
      normalized_text: routed.model?.normalized_text ?? null,
      detected_source_language: detection.language,
      code_mixed: detection.codeMixed,
      specialized_model_output: routed.model?.normalized_text ?? null,
      context,
      expressions,
      target_language: job.target_language,
      translation_style: job.translation_style,
    };

    let result = await translateWithGemini(baseInput);
    let validation = validateTranslation(message.original_text, result.translated_text, job.target_language);
    if (!validation.ok) {
      // One strict regeneration; then keep the result but flag it as uncertain.
      try {
        result = await translateWithGemini({
          ...baseInput,
          extra_instruction:
            `A previous attempt failed validation (${validation.issues.join(", ")}). ` +
            `CRITICAL: Produce ONLY genuine "${job.target_language}" output (for ta-Latn, translate meaning into Tamil first and write natural Tanglish—NEVER output Singlish/Sinhala words; for si-Latn, write natural Singlish—NEVER Tanglish/Tamil words; never leak Bengali/Devanagari/other scripts) and preserve all numbers, times, codes and URLs exactly.`,
        });
        validation = validateTranslation(message.original_text, result.translated_text, job.target_language);
      } catch { /* keep first result, flagged below */ }
    }

    const uncertain = !validation.ok || result.ambiguity_detected;
    await saveTranslation(
      {
        translated_text: result.translated_text,
        normalized_text: result.normalized_text || routed.model?.normalized_text || null,
        ambiguity_detected: uncertain,
        ambiguity_explanation: !validation.ok
          ? `Automatic checks could not confirm these details were preserved: ${validation.issues.join(", ")}`
          : result.ambiguity_explanation,
        context_message_ids: context.map((m) => m.id),
        context_hash: contextHash,
        model_identifier: geminiModel(),
      },
      {
        processing_route: routed.route,
        model_version: routed.model ? `${routed.model.model_identifier}@${routed.model.model_version}` : null,
        retrieved_expression_ids: expressions.map((e) => e.id),
        validation_status: validation.ok ? "passed" : "flagged",
      },
    );
    return "done";
  } catch (e) {
    const code = e instanceof GeminiError ? e.code : "pipeline_error";
    const retryable = e instanceof GeminiError ? e.retryable : true;
    await failOrRetry(db, job, code, retryable);
    return job.attempts >= MAX_ATTEMPTS || !retryable ? "failed" : "retry";
  }
}

/** Claims due jobs (FOR UPDATE SKIP LOCKED) and processes them with bounded concurrency. */
export async function processJobs(db: SupabaseClient, limit = 10, concurrency = 2) {
  const { data, error } = await db.rpc("claim_translation_jobs", {
    p_limit: limit,
    p_lock_seconds: 120,
    p_max_attempts: MAX_ATTEMPTS,
  });
  if (error) throw new Error("claim_failed");
  const jobs = (data ?? []) as Job[];
  const stats = { claimed: jobs.length, done: 0, retry: 0, failed: 0, skipped: 0 };
  let next = 0;
  const worker = async () => {
    while (next < jobs.length) {
      const job = jobs[next++];
      try {
        stats[await processJob(db, job)]++;
      } catch {
        await failOrRetry(db, job, "unexpected_error", true);
        stats.retry++;
      }
    }
  };
  await Promise.all(Array.from({ length: Math.min(concurrency, jobs.length) }, worker));
  return stats;
}
