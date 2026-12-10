import { requireUser } from "../_shared/auth.ts";
import { handle, HttpError, json } from "../_shared/error-handler.ts";
import { geminiModel, modelCandidates } from "../_shared/gemini.ts";
import { validateLanguageMatch } from "../_shared/translation-validation.ts";

const LANGUAGE_NAMES: Record<string, string> = {
  en: "English",
  si: "Sinhala (සිංහල)",
  ta: "Tamil (தமிழ்)",
  "si-Latn": "Singlish (Sinhala written naturally in Roman/Latin script)",
  "ta-Latn": "Tanglish (Sri Lankan Tamil written naturally in Roman/Latin script)",
};

const SYSTEM_INSTRUCTION =
  "You are Link To Lanka's Sri Lankan multilingual visual OCR and translation engine. " +
  "You receive a photo such as a Tamil, Sinhala, or English poster, news graphic, banner, flyer, notice, menu, circular, sign, or screenshot.\n\n" +
  "Follow these steps strictly in order:\n" +
  "1. OCR FIRST (extracted_text): Read ALL visible text in the image faithfully (including Tamil, Sinhala, English, Singlish, Tanglish, stylized headlines, dates, times, venues, prices, and social page names). Never hallucinate text not in the image. If NO readable text exists (e.g. a selfie or landscape), set has_text=false and return empty strings.\n" +
  "2. DETECT LANGUAGE (detected_language): Use a clean label such as 'Tamil', 'Sinhala', 'English', 'Tamil + English', or 'Sinhala + English'.\n" +
  "3. NATIVE SCRIPT BRIDGE (native_target_translation): Understand the true meaning in Sri Lankan context (e.g. Sinhala 'මුහුද ආපස්සට' means the sea receding/pulling back, 'තා.කා.' is the meteorological/technical centre, 'පීඩන අවපාතය' is a low-pressure depression).\n" +
  "   - If target_language_code is 'ta-Latn' (Tanglish): FIRST write the FULL accurate Tamil (தமிழ் script) translation of extracted_text into native_target_translation. NEVER transliterate Sinhala sounds into Tamil letters.\n" +
  "   - If target_language_code is 'si-Latn' (Singlish): FIRST write the FULL accurate Sinhala (සිංහල script) translation of extracted_text into native_target_translation.\n" +
  "   - Otherwise ('en', 'si', 'ta'), set native_target_translation to \"\".\n" +
  "4. TRANSLATE INTO TARGET LANGUAGE & STYLE (translated_text):\n" +
  "   - Preserve line breaks, quotes, numbers, dates, times, venues, and proper nouns (e.g. 'Weligama', 'APE BADULLA').\n" +
  "   - CRITICAL FOR TANGLISH ('ta-Latn'): Convert YOUR Tamil translation in step 3 into clean, grammatical, easy-to-read Sri Lankan Tanglish (Latin letters ONLY, zero Sinhala/Tamil script). NEVER romanize Sinhala words into Singlish! (For example: 'කාලගුණ විශේෂ පුවත්' -> 'Vaanilai sirappu seithi', NEVER 'Kala Guna Visesha Puwath'; 'වැලිගම මුහුද ආපස්සට' -> 'Weligama kadal pinvaangukirathu', NEVER 'Weligama muhuda aapasata'; 'සුළි කුණාටුවක්' -> 'suuravali', NEVER 'kunatuwak').\n" +
  "   - CRITICAL FOR SINGLISH ('si-Latn'): Convert YOUR Sinhala translation in step 3 into natural Romanized Sinhala (Singlish, Latin letters ONLY). NEVER romanize Tamil words into Tanglish!\n" +
  "   - CRITICAL FOR TAMIL ('ta') & SINHALA ('si'): NEVER phonetically transliterate ordinary words from another language (e.g. Sinhala 'පුවත්' -> Tamil 'செய்தி', NEVER 'புவத்'). Use ONLY the target script plus proper nouns/acronyms.\n" +
  "   - HONOUR translation_style EXPLICITLY:\n" +
  "     * 'natural': warm, clear, everyday idiomatic Sri Lankan phrasing.\n" +
  "     * 'formal': polite, respectful, grammatically complete news/official register (avoid slang).\n" +
  "     * 'casual': relaxed, friendly, everyday conversational chat phrasing.\n" +
  "5. NATIVE SUMMARY BRIDGE & SUMMARY (native_target_summary -> summary):\n" +
  "   - If target_language_code is 'ta-Latn' (or 'si-Latn'), first write a crisp 1-2 sentence summary in pure Tamil (or Sinhala) in native_target_summary, then convert that EXACT meaning into natural grammatical Tanglish (or Singlish) in summary. NEVER output English sentences in summary when target_language_code is 'ta-Latn', 'si-Latn', 'ta', or 'si'!\n" +
  "   - For 'en', 'si', 'ta', set native_target_summary to \"\" and write the 1-2 sentence summary directly in target_language and translation_style.\n\n" +
  "Return ONLY valid JSON matching the schema.";

const RESPONSE_SCHEMA = {
  type: "object",
  properties: {
    has_text: { type: "boolean" },
    detected_language: { type: "string" },
    extracted_text: { type: "string" },
    native_target_translation: { type: "string" },
    translated_text: { type: "string" },
    native_target_summary: { type: "string" },
    summary: { type: "string" },
  },
  required: [
    "has_text",
    "detected_language",
    "extracted_text",
    "native_target_translation",
    "translated_text",
    "native_target_summary",
    "summary",
  ],
  propertyOrdering: [
    "has_text",
    "detected_language",
    "extracted_text",
    "native_target_translation",
    "translated_text",
    "native_target_summary",
    "summary",
  ],
};

function visionModel(): string {
  return Deno.env.get("GEMINI_VISION_MODEL") ?? geminiModel();
}

interface ParsedVision {
  has_text?: boolean;
  detected_language?: string;
  extracted_text?: string;
  native_target_translation?: string;
  translated_text?: string;
  native_target_summary?: string;
  summary?: string;
}

async function invokeGeminiVision(
  apiKey: string,
  mimeType: string,
  imageBase64: string,
  promptPayload: Record<string, unknown>,
  candidates: string[],
): Promise<{ parsed: ParsedVision; model: string }> {
  let res: Response | null = null;
  let usedModel = candidates[0];
  for (const candidate of candidates) {
    usedModel = candidate;
    try {
      res = await fetch(
        `https://generativelanguage.googleapis.com/v1beta/models/${candidate}:generateContent`,
        {
          method: "POST",
          headers: {
            "Content-Type": "application/json",
            "x-goog-api-key": apiKey,
          },
          body: JSON.stringify({
            systemInstruction: { parts: [{ text: SYSTEM_INSTRUCTION }] },
            contents: [
              {
                role: "user",
                parts: [
                  { text: JSON.stringify(promptPayload) },
                  { inlineData: { mimeType, data: imageBase64 } },
                ],
              },
            ],
            generationConfig: {
              temperature: 0.1,
              responseMimeType: "application/json",
              responseSchema: RESPONSE_SCHEMA,
            },
          }),
          signal: AbortSignal.timeout(
            Number(Deno.env.get("GEMINI_TIMEOUT_MS") ?? 30000),
          ),
        },
      );
    } catch {
      res = null;
      continue;
    }
    if (res.ok) break;
    if (res.status !== 429 && res.status !== 503 && res.status !== 404) {
      break;
    }
  }

  if (!res) {
    throw new HttpError(504, "image_translation_timeout");
  }
  if (!res.ok) {
    throw new HttpError(
      res.status === 429 ? 429 : 502,
      `gemini_http_${res.status}`,
    );
  }

  const geminiBody = await res.json();
  const rawText = geminiBody?.candidates?.[0]?.content?.parts?.[0]?.text;
  if (typeof rawText !== "string" || !rawText.trim()) {
    throw new HttpError(502, "gemini_empty_response");
  }

  let parsed: ParsedVision;
  try {
    parsed = JSON.parse(rawText);
  } catch {
    throw new HttpError(502, "gemini_invalid_json");
  }
  return { parsed, model: usedModel };
}

/**
 * Stateless, zero-retention Photo OCR + Translation endpoint powered by
 * Google Gemini Multimodal Vision.
 *
 * Accepts `{ image_base64, mime_type, target_language, translation_style? }`.
 * Never writes image bytes or extracted text to Supabase.
 */
Deno.serve(handle(async (req) => {
  await requireUser(req);
  const body = await req.json().catch(() => null);
  const rawBase64 = typeof body?.image_base64 === "string"
    ? body.image_base64.trim()
    : "";
  const mimeType = typeof body?.mime_type === "string" &&
      body.mime_type.trim().startsWith("image/")
    ? body.mime_type.trim()
    : "image/jpeg";
  const targetLanguage = typeof body?.target_language === "string"
    ? body.target_language.trim()
    : "en";
  const translationStyle = typeof body?.translation_style === "string"
    ? body.translation_style.trim()
    : "natural";

  if (!rawBase64) {
    throw new HttpError(400, "missing_image");
  }
  if (!["en", "si", "ta", "si-Latn", "ta-Latn"].includes(targetLanguage)) {
    throw new HttpError(400, "invalid_target_language");
  }

  // Strip optional data URI prefix if caller passed one.
  const commaIdx = rawBase64.indexOf(",");
  const imageBase64 = rawBase64.startsWith("data:") && commaIdx > 0
    ? rawBase64.slice(commaIdx + 1)
    : rawBase64;

  // Guard against overly huge payloads (~10 MB base64).
  if (imageBase64.length > 14_000_000) {
    throw new HttpError(413, "image_too_large");
  }

  const apiKey = Deno.env.get("GEMINI_API_KEY");
  if (!apiKey) {
    throw new HttpError(503, "gemini_not_configured");
  }

  const promptPayload: Record<string, unknown> = {
    task: "ocr_and_translate_image",
    target_language: LANGUAGE_NAMES[targetLanguage] ?? targetLanguage,
    target_language_code: targetLanguage,
    translation_style: translationStyle,
  };

  const candidates = modelCandidates(visionModel());
  let { parsed, model: usedModel } = await invokeGeminiVision(
    apiKey,
    mimeType,
    imageBase64,
    promptPayload,
    candidates,
  );

  if (parsed.has_text) {
    const isRomanizedTarget = targetLanguage === "ta-Latn" || targetLanguage === "si-Latn";
    const textCheck = validateLanguageMatch(
      (parsed.translated_text ?? "").trim(),
      targetLanguage,
      { requireNonEnglish: isRomanizedTarget },
    );
    const summaryCheck = validateLanguageMatch(
      (parsed.summary ?? "").trim(),
      targetLanguage,
      { requireNonEnglish: isRomanizedTarget },
    );
    const issues = [...new Set([...textCheck.issues, ...summaryCheck.issues])];
    if (issues.length > 0) {
      try {
        const retryPayload = {
          ...promptPayload,
          previous_issues: issues,
          strict_correction_instruction:
            `Your previous output failed language/script validation (${issues.join(", ")}). ` +
            `CRITICAL: Fill native_target_translation and native_target_summary accurately FIRST, then convert every single line and sentence into genuine ${LANGUAGE_NAMES[targetLanguage] ?? targetLanguage} in ${translationStyle} style. Never output Singlish/Sinhala words for Tanglish, never output Tanglish/Tamil words for Singlish, and never output English sentences in summary.`,
        };
        const retryResult = await invokeGeminiVision(
          apiKey,
          mimeType,
          imageBase64,
          retryPayload,
          candidates,
        );
        const retryTextOk = validateLanguageMatch(
          (retryResult.parsed.translated_text ?? "").trim(),
          targetLanguage,
          { requireNonEnglish: isRomanizedTarget },
        ).ok;
        const retrySummaryOk = validateLanguageMatch(
          (retryResult.parsed.summary ?? "").trim(),
          targetLanguage,
          { requireNonEnglish: isRomanizedTarget },
        ).ok;
        if ((retryTextOk && retrySummaryOk) || !textCheck.ok) {
          parsed = retryResult.parsed;
          usedModel = retryResult.model;
        }
      } catch {
        // Keep first parsed response if corrective retry errors.
      }
    }
  }

  return json({
    has_text: Boolean(parsed.has_text),
    detected_language: (parsed.detected_language ?? "").trim(),
    summary: (parsed.summary ?? "").trim(),
    translated_text: (parsed.translated_text ?? "").trim(),
    extracted_text: (parsed.extracted_text ?? "").trim(),
    model: usedModel,
  });
}));
