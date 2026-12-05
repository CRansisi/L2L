export interface ValidationResult {
  ok: boolean;
  issues: string[];
}

const SCRIPT_RANGES: Array<[string, number, number]> = [
  ["si", 0x0d80, 0x0dff], // Sinhala
  ["ta", 0x0b80, 0x0bff], // Tamil
  ["bn", 0x0980, 0x09ff], // Bengali (caught leaking into Tamil output)
  ["hi", 0x0900, 0x097f], // Devanagari
  ["ml", 0x0d00, 0x0d7f], // Malayalam
  ["te", 0x0c00, 0x0c7f], // Telugu
  ["kn", 0x0c80, 0x0cff], // Kannada
];

const PATTERNS: Array<[string, RegExp]> = [
  ["url", /https?:\/\/[^\s)]+/gi],
  ["email", /[\w.+-]+@[\w-]+\.[\w.-]+/g],
  ["module_code", /\b[A-Z]{2,5}\s?\d{3,5}[A-Z]?\b/g],
  ["number", /\d+(?:[.:]\d+)?/g],
];

function countScripts(text: string): Record<string, number> {
  const counts: Record<string, number> = { latin: 0 };
  for (const ch of text) {
    const cp = ch.codePointAt(0)!;
    if ((cp >= 0x41 && cp <= 0x5a) || (cp >= 0x61 && cp <= 0x7a)) {
      counts.latin++;
      continue;
    }
    for (const [name, lo, hi] of SCRIPT_RANGES) {
      if (cp >= lo && cp <= hi) {
        counts[name] = (counts[name] ?? 0) + 1;
        break;
      }
    }
  }
  return counts;
}

/** Pulls out tokens that must survive translation unchanged. */
export function extractProtectedTokens(text: string): string[] {
  const found = new Set<string>();
  let rest = text;
  for (const [, re] of PATTERNS) {
    for (const m of rest.matchAll(re)) found.add(m[0].replace(/\s+/g, ""));
    rest = rest.replace(re, " "); // avoid double counting digits inside URLs/codes
  }
  return [...found];
}

/** Deterministic safeguards:
 *  1. Preserves dates/times/numbers/URLs/module codes.
 *  2. Blocks wrong-script leakage (e.g., Bengali characters in a Tamil translation,
 *     or Tamil/Sinhala script leaking into Romanized Tanglish/Singlish/English output).
 *  Negation and tense cannot be guaranteed by string matching; those rely on Gemini
 *  and user feedback. */
export function validateTranslation(
  original: string,
  translated: string,
  targetLanguage?: string,
): ValidationResult {
  const issues: string[] = [];
  if (!translated.trim()) {
    return { ok: false, issues: ["empty_translation"] };
  }

  const compactTranslation = translated.replace(/\s+/g, "");
  for (const token of extractProtectedTokens(original)) {
    if (!compactTranslation.includes(token)) issues.push(`missing_token:${token}`);
  }

  if (targetLanguage) {
    const counts = countScripts(translated);
    const allowedIndic = targetLanguage === "si" || targetLanguage === "ta"
      ? new Set([targetLanguage])
      : new Set<string>();

    for (const [script, n] of Object.entries(counts)) {
      if (script !== "latin" && n > 0 && !allowedIndic.has(script)) {
        issues.push(`unexpected_script:${script}(${n})`);
      }
    }

    const hasLetters = /\p{L}/u.test(original);
    if ((targetLanguage === "si" || targetLanguage === "ta") && hasLetters) {
      if ((counts[targetLanguage] ?? 0) === 0) {
        issues.push(`missing_target_script:${targetLanguage}`);
      }
    }
    if ((targetLanguage === "ta-Latn" || targetLanguage === "si-Latn" || targetLanguage === "en") && hasLetters) {
      if ((counts.latin ?? 0) === 0) {
        issues.push("missing_latin_script");
      }
    }
  }

  if (original.length > 12) {
    const ratio = translated.length / original.length;
    if (ratio < 0.2 || ratio > 6) issues.push("suspicious_length_ratio");
  }
  return { ok: issues.length === 0, issues };
}
