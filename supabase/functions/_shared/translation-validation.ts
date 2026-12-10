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

// Unambiguous Singlish words that should never dominate/appear in a Tanglish (ta-Latn) translation.
const SINGLISH_ONLY_MARKERS = new Set([
  "puwath", "puvath", "muhuda", "muhudu", "aapasata", "aapassata", "apasata", "apassata",
  "kunatuwak", "kunatuvak", "kunattuvak", "kunatuwa", "kunaatuwa", "lankawa", "lankava",
  "lankawe", "lankave", "desata", "thiyenawa", "thiyanawa", "karanna", "karanawa",
  "karanne", "karana", "watinawa", "vatinava", "wardanaya", "vardhanaya", "avapatha",
  "awapaatha", "awpaathaya", "peedana", "pidana", "kenekma", "monawa", "monava", "unath",
  "inna", "innawa", "arakshithawa", "aarakshithava", "arakshava", "arakshawa", "arakshawam",
  "kaalaguna", "kalaguna", "vishesha", "visesa", "idiri", "ithiri", "paya", "dewal",
  "deval", "darunu", "nethath", "hama", "awadanayen", "avadanayen", "kohomada", "mokada",
  "ehema", "ehenam", "oyata", "oyage", "naha", "nathi", "puluwan", "balanna", "kiyala",
  "kiyanawa", "kiyanne", "yanawa", "gihin", "hondai", "hodai", "oya", "mage", "api",
  "eyala", "weyi", "dakwa", "dakva", "meka", "meken", "memagin", "thula", "wetha", "wenna",
  "wena", "wenawa", "parissam", "parissamin", "prakashaya", "danuwath", "danvima",
]);

// Unambiguous Tanglish words that should never appear in a Singlish (si-Latn) translation.
const TANGLISH_ONLY_MARKERS = new Set([
  "vaanilai", "vanilai", "sirappu", "seithi", "seidhi", "kadal", "suuravali", "suravali",
  "puyal", "manithiyalangalil", "manithiyalangal", "manithiyangil", "irukku", "irukko",
  "irunga", "irungal", "irukkum", "irukkavum", "irukka", "pannunga", "pannuven", "panren",
  "panreenga", "enakku", "unakku", "ungalukku", "ennoda", "unnoda", "sollunga", "solren",
  "vaanga", "ponga", "paathukaappu", "pathukappu", "paathukaappaga", "pathukappaga",
  "paathukaappahavum", "paathukappakavum", "paathukaappaaka", "paathukappaaka",
  "mudiyuma", "theriyuma", "theriyala", "vendam", "venum", "vilakkamaga", "ellorum",
  "ellaarum", "ellarum", "konjam", "aanaal", "aamam", "illai", "epdi", "kavanamaka",
  "kavanamahavum", "kavanamakavum", "kavanamaaka", "nokki", "ilankaiyai", "ilankaikku",
  "ilankai", "adutha", "nadanthalum", "arugil", "arukil", "mukkiyam", "mukkiyamaanathu",
  "pinvaangukirathu", "pinvaanguvathaahavum", "ulvaangukirathu", "echcharikkai",
  "echariqqaiya", "idhu", "ithu", "indha", "intha", "patriya", "pathiyaana",
  "therivikkappattullathu", "kurippidappattullathu", "koorappattullathu", "varum", "varalaam",
  "vendum", "irundhaalum", "irunthaalum", "evvaaru", "anaivarum", "enru", "endru",
]);

const COMMON_ENGLISH_WORDS = new Set([
  "the", "is", "are", "was", "were", "be", "been", "to", "of", "and", "or", "in", "on", "at",
  "for", "with", "this", "that", "it", "you", "we", "they", "a", "an", "as", "by", "from",
  "about", "into", "through", "during", "within", "near", "next", "hours", "weather", "alert",
  "warning", "warns", "post", "news", "cyclone", "storm", "sea", "everyone", "stay", "safe",
  "please", "what", "how", "will", "would", "could", "should", "may", "can", "also", "all",
  "their", "there", "these", "those", "has", "have", "had", "not", "no", "yes", "very",
]);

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

function romanizedWords(text: string): string[] {
  return text.toLowerCase().match(/[a-z]+/g) ?? [];
}

/** Validates script purity and Singlish/Tanglish language boundaries. */
export function validateLanguageMatch(
  translated: string,
  targetLanguage: string,
  options: { requireNonEnglish?: boolean } = {},
): ValidationResult {
  const issues: string[] = [];
  const trimmed = translated.trim();
  if (!trimmed) {
    return { ok: false, issues: ["empty_translation"] };
  }

  const counts = countScripts(trimmed);
  const allowedIndic = targetLanguage === "si" || targetLanguage === "ta"
    ? new Set([targetLanguage])
    : new Set<string>();

  for (const [script, n] of Object.entries(counts)) {
    if (script !== "latin" && n > 0 && !allowedIndic.has(script)) {
      issues.push(`unexpected_script:${script}(${n})`);
    }
  }

  const hasLetters = /\p{L}/u.test(trimmed);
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

  if (targetLanguage === "ta-Latn" || targetLanguage === "si-Latn") {
    const words = romanizedWords(trimmed);
    const siHits = words.filter((w) => SINGLISH_ONLY_MARKERS.has(w));
    const taHits = words.filter((w) => TANGLISH_ONLY_MARKERS.has(w));
    const enHits = words.filter((w) => COMMON_ENGLISH_WORDS.has(w));

    if (targetLanguage === "ta-Latn") {
      if (siHits.length >= 2 || (siHits.length >= 1 && taHits.length === 0)) {
        issues.push(`wrong_romanized_language:singlish_in_tanglish(${[...new Set(siHits)].slice(0, 5).join(",")})`);
      }
      if (options.requireNonEnglish && words.length >= 5 && taHits.length === 0 && enHits.length >= Math.ceil(words.length * 0.45)) {
        issues.push("english_drift_in_tanglish");
      }
    } else {
      if (taHits.length >= 2 || (taHits.length >= 1 && siHits.length === 0)) {
        issues.push(`wrong_romanized_language:tanglish_in_singlish(${[...new Set(taHits)].slice(0, 5).join(",")})`);
      }
      if (options.requireNonEnglish && words.length >= 5 && siHits.length === 0 && enHits.length >= Math.ceil(words.length * 0.45)) {
        issues.push("english_drift_in_singlish");
      }
    }
  }

  return { ok: issues.length === 0, issues };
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
    const langCheck = validateLanguageMatch(translated, targetLanguage);
    for (const issue of langCheck.issues) {
      if (!issues.includes(issue)) issues.push(issue);
    }
  }

  if (original.length > 12) {
    const ratio = translated.length / original.length;
    if (ratio < 0.2 || ratio > 6) issues.push("suspicious_length_ratio");
  }
  return { ok: issues.length === 0, issues };
}
