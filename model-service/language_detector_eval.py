"""
Language detection comparison (experimental only; does NOT modify production):
  1. Current L2L baseline (mirrors supabase/functions/_shared/language-detection.ts)
  2. Enhanced Sri Lankan / Jaffna Tanglish + Singlish lexicon + morphological suffix detector
"""

import re
import time
from dataclasses import dataclass
from typing import Dict, List, Set

WORD_RE = re.compile(r"[a-zA-Z]+")

# Exact marker sets mirrored from current production language-detection.ts
CURRENT_SINGLISH: Set[str] = set((
    "machan machang machn ada heta eka ekak ekata eke thiyenawa thiyenawada thiyanawa naha nathi "
    "karanna karanawa mama mn mata oya oyata oyage wade wada goda damma kohomada mokada ayye akka "
    "hari ela gihin yanawa yanna balanna kiyala nam dan passe kalin awa giya thama nane puluwan "
    "ehenam ehema mage api ape eyala eya ithin ithaa kamak naa nehe hondai hodai lassanai"
).split())

CURRENT_TANGLISH: Set[str] = set((
    "naan nee enakku unakku irukka irukku illa illai puriyala puriyudhu varen varuven poren pona "
    "naalaikku naalaiku nalaiku innaiku indhaiku innikku epdi seri machi dei ponga vanga romba semma "
    "nalla mudinjuthu mudinchiduchu pannunga panren pannunum solren sollunga theriyala theriyum "
    "paaru aprm apdi ippo ippadi vandhachu vandhuten enga inga anga ennoda unnoda avan aval "
    "irukkanum vendam venum paathen kelunga mudiyala"
).split())

CURRENT_ENGLISH: Set[str] = set((
    "the is are was were be to of and or in on at for with this that it you we they i my your "
    "do does did not no yes ok okay thanks thank please when where what why how who which will "
    "can could should would have has had there here today tomorrow yesterday lecture meeting "
    "assignment exam class submit deadline hello hi bro cancel cancelled time at am pm if so "
    "but all from by about out up down any some more than then now just"
).split())

# Enhanced Sri Lankan & Jaffna Tamil Tanglish vocabulary + morphological suffixes
SL_TANGLISH_EXTRA: Set[str] = set((
    "innaikku indhaikku irukko irukkaa aayiducha aagalla aaguvinam varuvinamo varuveenamo "
    "neenga nan poyittu vaaren vaanga pannalaam pannitten panniten pannitaanga ondrum sollalla "
    "sollala thaan engada ungada vidiyam manikku aagaama munnadiye munnadi intha vanthatah "
    "kaattalla aama vazhiyaa mudichitten mudichiten mudinjiducha innum sari athu eppo "
    "vilangalla konjam kooda ku la um ah da en"
).split())

SL_SINGLISH_EXTRA: Set[str] = set((
    "elama wenas kalama wenneth neda okkatama hariyata enawada wala tika katada une natte "
    "balannath ekath"
).split())

TANGLISH_SUFFIXES = (
    "kku", "aaga", "aama", "vinam", "vinamo", "itten", "iten", "iducha", "taanga",
    "alla", "alla?", "alaam", "udhu", "uthu", "unga", "iyala",
)


def _script_counts(text: str) -> Dict[str, int]:
    si = ta = lat = 0
    for ch in text:
        cp = ord(ch)
        if 0x0D80 <= cp <= 0x0DFF:
            si += 1
        elif 0x0B80 <= cp <= 0x0BFF:
            ta += 1
        elif (0x41 <= cp <= 0x5A) or (0x61 <= cp <= 0x7A):
            lat += 1
    return {"si": si, "ta": ta, "latin": lat}


def detect_current_baseline(text: str) -> str:
    sc = _script_counts(text)
    if sc["si"] + sc["ta"] > 0:
        return "si" if sc["si"] >= sc["ta"] else "ta"
    tokens = [w.lower() for w in WORD_RE.findall(text)]
    si = sum(1 for t in tokens if t in CURRENT_SINGLISH)
    ta = sum(1 for t in tokens if t in CURRENT_TANGLISH)
    en = sum(1 for t in tokens if t in CURRENT_ENGLISH)
    if si > ta:
        return "si-Latn"
    if ta > si:
        return "ta-Latn"
    if si > 0 and si == ta:
        return "unknown"
    if en > 0 and en >= len(tokens) / 2:
        return "en"
    return "unknown"


def detect_enhanced_sl(text: str) -> str:
    sc = _script_counts(text)
    if sc["si"] + sc["ta"] > 0:
        return "si" if sc["si"] >= sc["ta"] else "ta"
    tokens = [w.lower() for w in WORD_RE.findall(text)]
    # Note: 'machan' is shared across Singlish and Sri Lankan Tamil; weight it 0.5 for both
    # so unambiguous Tamil/Sinhala words always win!
    si_score = 0.0
    ta_score = 0.0
    en_score = 0.0
    for t in tokens:
        if t == "machan":
            si_score += 0.5
            ta_score += 0.5
            continue
        if t in CURRENT_SINGLISH or t in SL_SINGLISH_EXTRA:
            si_score += 1.0
        if t in CURRENT_TANGLISH or t in SL_TANGLISH_EXTRA:
            ta_score += 1.0
        elif len(t) >= 5 and any(t.endswith(suf) for suf in TANGLISH_SUFFIXES):
            ta_score += 0.8
        if t in CURRENT_ENGLISH:
            en_score += 1.0

    if ta_score > si_score and ta_score >= 1.0:
        return "ta-Latn"
    if si_score > ta_score and si_score >= 1.0:
        return "si-Latn"
    if en_score > 0 and en_score >= len(tokens) / 2:
        return "en"
    return "unknown"


@dataclass
class DetectionEvalSummary:
    total: int
    baseline_correct: int
    enhanced_correct: int
    baseline_accuracy: float
    enhanced_accuracy: float
    mean_latency_ms: float
    details: List[Dict]


def run_detection_benchmark(samples) -> DetectionEvalSummary:
    base_ok = enh_ok = 0
    details: List[Dict] = []
    t0 = time.perf_counter()
    for s in samples:
        b = detect_current_baseline(s.text)
        e = detect_enhanced_sl(s.text)
        base_ok += int(b == s.source_language)
        enh_ok += int(e == s.source_language)
        details.append(
            {
                "id": s.id,
                "expected": s.source_language,
                "baseline": b,
                "enhanced": e,
                "baseline_ok": b == s.source_language,
                "enhanced_ok": e == s.source_language,
            }
        )
    elapsed_ms = (time.perf_counter() - t0) * 1000.0
    n = len(samples)
    return DetectionEvalSummary(
        total=n,
        baseline_correct=base_ok,
        enhanced_correct=enh_ok,
        baseline_accuracy=round(base_ok / n, 3),
        enhanced_accuracy=round(enh_ok / n, 3),
        mean_latency_ms=round(elapsed_ms / n, 4),
        details=details,
    )
