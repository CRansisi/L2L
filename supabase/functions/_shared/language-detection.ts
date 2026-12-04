import { tokenize } from "./normalize.ts";

export type DetectedLanguage = "si" | "ta" | "en" | "si-Latn" | "ta-Latn" | "unknown";

export interface Detection {
  language: DetectedLanguage;
  codeMixed: boolean;
  /** Heuristic only; not a calibrated probability. */
  confidence: "high" | "medium" | "low";
  note: string;
}

// Hand-written marker vocabularies for Romanized text. Deliberately excludes words
// that are common in both languages or in English ("da", "enna", "one", "sari").
const SINGLISH = new Set((
  "machan machang machn ada heta eka ekak ekata eke thiyenawa thiyenawada thiyanawa naha nathi " +
  "karanna karanawa mama mn mata oya oyata oyage wade wada goda damma kohomada mokada ayye akka " +
  "hari ela gihin yanawa yanna balanna kiyala nam dan passe kalin awa giya thama nane puluwan " +
  "ehenam ehema mage api ape eyala eya ithin ithaa kamak naa nehe hondai hodai lassanai"
).split(" "));

const TANGLISH = new Set((
  "naan nee enakku unakku irukka irukku illa illai puriyala puriyudhu varen varuven poren pona " +
  "naalaikku naalaiku nalaiku innaiku indhaiku innikku epdi seri machi dei ponga vanga romba semma " +
  "nalla mudinjuthu mudinchiduchu pannunga panren pannunum solren sollunga theriyala theriyum " +
  "paaru aprm apdi ippo ippadi vandhachu vandhuten enga inga anga ennoda unnoda avan aval " +
  "irukkanum vendam venum paathen kelunga mudiyala"
).split(" "));

const ENGLISH = new Set((
  "the is are was were be to of and or in on at for with this that it you we they i my your " +
  "do does did not no yes ok okay thanks thank please when where what why how who which will " +
  "can could should would have has had there here today tomorrow yesterday lecture meeting " +
  "assignment exam class submit deadline hello hi bro cancel cancelled time at am pm if so " +
  "but all from by about out up down any some more than then now just today"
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
  const si = tokens.filter((t) => SINGLISH.has(t)).length;
  const ta = tokens.filter((t) => TANGLISH.has(t)).length;
  const en = tokens.filter((t) => ENGLISH.has(t)).length;

  if (si > ta) {
    return { language: "si-Latn", codeMixed: en > 0, confidence: si >= 2 ? "high" : "medium", note: "romanized Sinhala markers" };
  }
  if (ta > si) {
    return { language: "ta-Latn", codeMixed: en > 0, confidence: ta >= 2 ? "high" : "medium", note: "romanized Tamil markers" };
  }
  if (si > 0 && si === ta) {
    return { language: "unknown", codeMixed: en > 0, confidence: "low", note: "ambiguous Romanized input" };
  }
  if (en > 0 && en >= tokens.length / 2) {
    return { language: "en", codeMixed: false, confidence: en >= 2 ? "high" : "medium", note: "english vocabulary" };
  }
  return { language: "unknown", codeMixed: false, confidence: "low", note: "no reliable markers; Latin script not assumed English" };
}
