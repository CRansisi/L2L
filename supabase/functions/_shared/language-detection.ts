import { tokenize } from "./normalize.ts";

export type DetectedLanguage = "si" | "ta" | "en" | "si-Latn" | "ta-Latn" | "unknown";

export interface Detection {
  language: DetectedLanguage;
  codeMixed: boolean;
  /** Heuristic only; not a calibrated probability. */
  confidence: "high" | "medium" | "low";
  note: string;
}

// Shared across Singlish and Sri Lankan Tamil; weighted neutrally so unambiguous
// Sinhala or Tamil words in the same message decide the language.
const SHARED_SL = new Set(["machan", "machang", "machn"]);

const SINGLISH = new Set((
  "ada heta eka ekak ekata eke thiyenawa thiyenawada thiyanawa naha nathi " +
  "karanna karanawa mama mn mata oya oyata oyage wade wada goda damma kohomada mokada ayye akka " +
  "hari ela elama gihin yanawa yanna balanna kiyala nam dan passe kalin awa giya thama nane puluwan " +
  "ehenam ehema mage api ape eyala eya ithin ithaa kamak naa nehe hondai hodai lassanai " +
  "wenas kalama wenneth neda okkatama hariyata enawada wala tika katada une natte balannath ekath"
).split(" "));

// Includes both general Tanglish and Sri Lankan / Jaffna Tamil conversational forms.
const TANGLISH = new Set((
  "naan nan nee neenga enakku unakku irukka irukku irukko irukkaa illa illai puriyala puriyudhu " +
  "vilangalla varen vaaren varuven poren pona poyittu naalaikku naalaiku nalaiku innaikku innaiku " +
  "indhaiku indhaikku innikku epdi seri machi dei ponga vanga vaanga romba semma nalla mudinjuthu " +
  "mudinchiduchu mudichitten mudichiten mudinjiducha pannunga panren pannunum pannalaam pannitten " +
  "panniten pannitaanga solren sollunga sollalla sollala theriyala theriyum paaru aprm apdi ippo " +
  "ippadi vandhachu vandhuten vanthatah enga inga anga ennoda unnoda engada ungada avan aval " +
  "irukkanum vendam venum paathen kelunga mudiyala aayiducha aagalla aaguvinam varuvinamo " +
  "varuveenamo ondrum thaan vidiyam manikku aagaama munnadiye munnadi intha kaattalla aama " +
  "vazhiyaa innum sari athu eppo konjam kooda ku la um ah da en"
).split(" "));

const TANGLISH_SUFFIXES = [
  "kku", "aaga", "aama", "vinam", "vinamo", "itten", "iten",
  "iducha", "taanga", "alla", "alaam", "udhu", "uthu", "unga", "iyala",
];

const ENGLISH = new Set((
  "the is are was were be to of and or in on at for with this that it you we they i my your " +
  "do does did not no yes ok okay thanks thank please when where what why how who which will " +
  "can could should would have has had there here today tomorrow yesterday lecture meeting " +
  "assignment exam class submit deadline hello hi bro cancel cancelled time at am pm if so " +
  "but all from by about out up down any some more than then now just"
).split(" "));

function scriptCounts(text: string) {
  let sinhala = 0, tamil = 0, latin = 0;
  for (const ch of text) {
    const c = ch.codePointAt(0)!;
    if (c >= 0x0d80 && c <= 0x0dff) sinhala++;
    else if (c >= 0x0b80 && c <= 0x0bff) tamil++;
    else if ((c >= 0x41 && c <= 0x5a) || (c >= 0x61 && c <= 0x7a)) latin++;
  }
  return { sinhala, tamil, latin };
}

export function detectLanguage(text: string): Detection {
  const { sinhala, tamil, latin } = scriptCounts(text);
  const native = sinhala + tamil;

  if (native > 0) {
    const language: DetectedLanguage = sinhala >= tamil ? "si" : "ta";
    const bothScripts = sinhala > 0 && tamil > 0;
    const codeMixed = bothScripts || latin / (native + latin) > 0.15;
    return {
      language,
      codeMixed,
      confidence: bothScripts ? "medium" : "high",
      note: codeMixed ? "native script with Latin words" : "native script",
    };
  }

  const tokens = tokenize(text);
  let si = 0, ta = 0, en = 0;
  for (const t of tokens) {
    if (SHARED_SL.has(t)) {
      si += 0.5;
      ta += 0.5;
      continue;
    }
    if (SINGLISH.has(t)) si += 1;
    if (TANGLISH.has(t)) {
      ta += 1;
    } else if (t.length >= 5 && TANGLISH_SUFFIXES.some((s) => t.endsWith(s))) {
      ta += 0.8;
    }
    if (ENGLISH.has(t)) en += 1;
  }

  if (ta > si && ta >= 1) {
    return { language: "ta-Latn", codeMixed: en > 0, confidence: ta >= 2 ? "high" : "medium", note: "romanized Tamil / SL Tanglish markers" };
  }
  if (si > ta && si >= 1) {
    return { language: "si-Latn", codeMixed: en > 0, confidence: si >= 2 ? "high" : "medium", note: "romanized Sinhala markers" };
  }
  if (si > 0 && si === ta) {
    return { language: "unknown", codeMixed: en > 0, confidence: "low", note: "ambiguous Romanized input" };
  }
  if (en > 0 && en >= tokens.length / 2) {
    return { language: "en", codeMixed: false, confidence: en >= 2 ? "high" : "medium", note: "english vocabulary" };
  }
  return { language: "unknown", codeMixed: false, confidence: "low", note: "no reliable markers; Latin script not assumed English" };
}
