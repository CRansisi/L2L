import { assert, assertEquals } from "jsr:@std/assert@1";
import { detectLanguage } from "./language-detection.ts";
import { extractProtectedTokens, validateTranslation } from "./translation-validation.ts";
import { normalizeText } from "./normalize.ts";

Deno.test("detects romanized Sinhala (not English)", () => {
  assertEquals(detectLanguage("Machan ada lecture eka thiyenawada?").language, "si-Latn");
  assertEquals(detectLanguage("Mn wade goda damma").language, "si-Latn");
  assertEquals(detectLanguage("Heta assignment eka submit karanna one").language, "si-Latn");
});

Deno.test("detects romanized Tamil including Sri Lankan / Jaffna expressions", () => {
  assertEquals(detectLanguage("Naan naalaikku varen").language, "ta-Latn");
  assertEquals(detectLanguage("Enakku assignment puriyala").language, "ta-Latn");
  assertEquals(detectLanguage("Innaiku meeting irukka?").language, "ta-Latn");
  assertEquals(detectLanguage("machan innaikku 10.30am lecture irukko?").language, "ta-Latn");
  assertEquals(detectLanguage("neenga naalaikku campus ku varuvinamo?").language, "ta-Latn");
  assertEquals(detectLanguage("intha notification vanthatah?").language, "ta-Latn");
});

Deno.test("detects native scripts and code-mixing", () => {
  assertEquals(detectLanguage("මචං අද meeting එක තියෙනවද?").language, "si");
  assert(detectLanguage("මචං අද meeting එක තියෙනවද?").codeMixed);
  assertEquals(detectLanguage("நாளைக்கு lecture இருக்கா?").language, "ta");
});

Deno.test("English and unknown Latin text", () => {
  assertEquals(detectLanguage("Is the exam on Friday?").language, "en");
  assertEquals(detectLanguage("xqzv plmk").language, "unknown");
});

Deno.test("validation keeps numbers, times, urls and module codes", () => {
  const original = "Ada lecture eka naha. Heta 10ta thiyenawa. CS3012 https://l2l.lk/x";
  assert(extractProtectedTokens(original).includes("10"));
  assert(extractProtectedTokens(original).includes("CS3012"));
  assert(validateTranslation(original, "There is no lecture today. It is at 10 tomorrow. CS3012 https://l2l.lk/x").ok);
  const bad = validateTranslation(original, "There is no lecture. It is at 11 tomorrow. CS3012 https://l2l.lk/x", "en");
  assertEquals(bad.ok, false);
  assert(bad.issues.includes("missing_token:10"));

  const bengaliLeak = validateTranslation(
    "okkatama messages hariyata enawada group chat wala",
    "গ্রুপ சாட்களில் எல்லா மெசேஜ்களும் சரியாக வருகிறதா?",
    "ta",
  );
  assertEquals(bengaliLeak.ok, false);
  assert(bengaliLeak.issues.some((i) => i.startsWith("unexpected_script:bn")));

  const tamilInTanglish = validateTranslation("Machan ada lecture eka naha.", "மச்சான் இன்னைக்கு lecture இல்ல.", "ta-Latn");
  assertEquals(tamilInTanglish.ok, false);
});

Deno.test("normalization keeps Sinhala combining marks", () => {
  assertEquals(normalizeText("වැඩේ ගොඩ දැම්මා!"), "වැඩේ ගොඩ දැම්මා");
  assertEquals(normalizeText("Machaaaan!!"), "machaan");
});
