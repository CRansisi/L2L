import { requireUser } from "../_shared/auth.ts";
import { handle, HttpError, json } from "../_shared/error-handler.ts";

const LANGUAGE_NAMES: Record<string, string> = {
  en: "English",
  si: "Sinhala (සිංහල)",
  ta: "Tamil (தமிழ்)",
  "si-Latn": "Singlish (Sinhala written naturally in Roman/Latin script)",
  "ta-Latn": "Tanglish (Sri Lankan Tamil written naturally in Roman/Latin script)",
};

const SYSTEM_INSTRUCTION =
  "You are Link To Lanka's Sri Lankan multilingual visual OCR and translation engine. " +
  "You receive a photo such as a Tamil/Sinhala/English poster, banner, flyer, notice, menu, circular, sign, or screenshot. " +
  "1. Carefully read ALL visible text in the image (including Tamil, Sinhala, English, Singlish, Tanglish, stylized headlines, dates, times, venues, prices, and contact numbers). " +
  "2. If there is NO readable text in the image (for example, a plain selfie or landscape photo), set has_text=false and return empty strings for extracted_text, translated_text, and summary. " +
  "3. If readable text exists, set has_text=true, identify detected_language (e.g. 'Tamil', 'Sinhala', 'English', 'Tamil + English', 'Sinhala + English'), put the faithfully transcribed text in extracted_text, translate the full meaning naturally into the requested target_language in translated_text (preserving line breaks, names, dates, venues, and numbers), and write a crisp 1-2 sentence summary in target_language explaining what the poster/photo is about. " +
  "4. Respect Sri Lankan Tamil (Jaffna/Colombo), Sinhala, and local cultural context. Never hallucinate text that is not visible in the image. " +
  "5. NEVER phonetically transliterate ordinary source-language words into the target script (for example, translate Sinhala 'පුවත්' into Tamil as 'செய்தி', NEVER 'புவத்'). Only transliterate proper nouns such as place names, people, or brand names. " +
  "Return ONLY valid JSON matching the schema.";

const RESPONSE_SCHEMA = {
  type: "object",
  properties: {
    has_text: { type: "boolean" },
    detected_language: { type: "string" },
    summary: { type: "string" },
    translated_text: { type: "string" },
    extracted_text: { type: "string" },
  },
  required: [
    "has_text",
    "detected_language",
    "summary",
    "translated_text",
    "extracted_text",
  ],
};

function visionModel(): string {
  return (
    Deno.env.get("GEMINI_VISION_MODEL") ??
    Deno.env.get("GEMINI_MODEL") ??
    "gemini-3.5-flash-lite"
  );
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

  const promptPayload = {
    task: "ocr_and_translate_image",
    target_language: LANGUAGE_NAMES[targetLanguage] ?? targetLanguage,
    target_language_code: targetLanguage,
    translation_style: translationStyle,
  };

  const primaryModel = visionModel();
  const candidates = [...new Set([primaryModel, "gemini-3.5-flash-lite", "gemini-flash-lite-latest"])];

  let res: Response | null = null;
  let usedModel = primaryModel;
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

  let parsed: {
    has_text?: boolean;
    detected_language?: string;
    summary?: string;
    translated_text?: string;
    extracted_text?: string;
  };
  try {
    parsed = JSON.parse(rawText);
  } catch {
    throw new HttpError(502, "gemini_invalid_json");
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
