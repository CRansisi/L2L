export interface ValidationResult {
  ok: boolean;
  issues: string[];
}

const PATTERNS: Array<[string, RegExp]> = [
  ["url", /https?:\/\/[^\s)]+/gi],
  ["email", /[\w.+-]+@[\w-]+\.[\w.-]+/g],
  ["module_code", /\b[A-Z]{2,5}\s?\d{3,5}[A-Z]?\b/g],
  ["number", /\d+(?:[.:]\d+)?/g],
];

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

/** Deterministic safeguards only: dates/times/numbers/URLs/module codes must be
 *  preserved. Negation and tense (e.g. "tomorrow" vs "today") CANNOT be verified
 *  by string matching; those rely on Gemini's ambiguity flag and user feedback. */
export function validateTranslation(original: string, translated: string): ValidationResult {
  const issues: string[] = [];
  const compactTranslation = translated.replace(/\s+/g, "");
  for (const token of extractProtectedTokens(original)) {
    if (!compactTranslation.includes(token)) issues.push(`missing_token:${token}`);
  }
  if (!translated.trim()) issues.push("empty_translation");
  if (original.length > 12) {
    const ratio = translated.length / original.length;
    if (ratio < 0.2 || ratio > 6) issues.push("suspicious_length_ratio");
  }
  return { ok: issues.length === 0, issues };
}
