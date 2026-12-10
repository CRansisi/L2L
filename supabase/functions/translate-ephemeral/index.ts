import { requireUser } from "../_shared/auth.ts";
import { ContextMessage } from "../_shared/context-retrieval.ts";
import { handle, HttpError, json } from "../_shared/error-handler.ts";
import { retrieveExpressions } from "../_shared/expression-retrieval.ts";
import { translateWithGemini } from "../_shared/gemini.ts";
import { detectLanguage } from "../_shared/language-detection.ts";
import { routeMessage } from "../_shared/model-router.ts";
import { adminClient } from "../_shared/supabase.ts";
import { validateTranslation } from "../_shared/translation-validation.ts";

/**
 * Stateless, zero-retention translation endpoint for client-side E2EE messages.
 *
 * The recipient decrypts the ciphertext locally on their device and sends only
 * the decrypted snippet + optional ephemeral local session context over TLS.
 * This function NEVER writes plaintext or translations to Supabase.
 */
Deno.serve(handle(async (req) => {
  await requireUser(req);
  const body = await req.json().catch(() => null);
  const text = typeof body?.text === "string" ? body.text.trim() : "";
  const targetLanguage = typeof body?.target_language === "string" ? body.target_language.trim() : "en";
  const translationStyle = typeof body?.translation_style === "string" ? body.translation_style.trim() : "natural";
  const rawContext = Array.isArray(body?.recent_context) ? body.recent_context : [];

  if (!text) {
    throw new HttpError(400, "empty_text");
  }
  if (!["en", "si", "ta", "si-Latn", "ta-Latn"].includes(targetLanguage)) {
    throw new HttpError(400, "invalid_target_language");
  }

  const detection = detectLanguage(text);
  if (detection.language === targetLanguage && !detection.codeMixed) {
    return json({
      translated_text: text,
      detected_language: detection.language,
      ambiguity_detected: false,
      is_same_language: true,
    });
  }

  const routed = await routeMessage(text, detection);
  const db = adminClient();
  const expressions = await retrieveExpressions(
    db,
    [text, routed.model?.normalized_text ?? ""].join(" "),
  );

  const context: ContextMessage[] = rawContext
    .slice(-5)
    .filter((item: unknown): item is { speaker?: string; text?: string; is_reply_target?: boolean } =>
      Boolean(item && typeof item === "object" && typeof (item as { text?: unknown }).text === "string")
    )
    .map((item, idx) => ({
      id: `ephemeral-${idx}`,
      speaker: (item.speaker || "Participant").slice(0, 60),
      text: (item.text || "").slice(0, 500),
      is_reply_target: Boolean(item.is_reply_target),
    }));

  const baseInput = {
    original_text: text,
    normalized_text: routed.model?.normalized_text ?? null,
    detected_source_language: detection.language,
    code_mixed: detection.codeMixed,
    specialized_model_output: routed.model?.normalized_text ?? null,
    context,
    expressions,
    target_language: targetLanguage,
    translation_style: translationStyle,
  };

  let out = await translateWithGemini(baseInput);
  let check = validateTranslation(text, out.translated_text, targetLanguage);
  if (!check.ok) {
    try {
      out = await translateWithGemini({
        ...baseInput,
        extra_instruction:
          `A previous attempt failed validation (${check.issues.join(", ")}). ` +
          `CRITICAL: Produce ONLY genuine "${targetLanguage}" output in ${translationStyle} style (for ta-Latn, write natural Tanglish—never Singlish; for si-Latn, write natural Singlish—never Tanglish; never leak wrong Indic scripts) and preserve all numbers, times, codes and URLs.`,
      });
      check = validateTranslation(text, out.translated_text, targetLanguage);
    } catch {
      // Fall back to check result below.
    }
  }
  if (!check.ok) {
    return json({
      translated_text: text,
      detected_language: detection.language,
      ambiguity_detected: true,
      is_same_language: false,
    });
  }

  return json({
    translated_text: out.translated_text,
    detected_language: detection.language,
    ambiguity_detected: Boolean(out.ambiguity_detected),
    is_same_language: false,
  });
}));
