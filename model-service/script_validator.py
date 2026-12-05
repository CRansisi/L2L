"""
Output script validator and protected-token checker for L2L translations.

Catches bugs observed in live production data, such as Bengali script ("গ্রুপ")
leaking into a Tamil ("ta") translation, or missing numbers/times/module codes/URLs.
"""

import re
from dataclasses import dataclass, field
from typing import Dict, List, Tuple

SCRIPT_RANGES: Dict[str, Tuple[int, int]] = {
    "si": (0x0D80, 0x0DFF),  # Sinhala
    "ta": (0x0B80, 0x0BFF),  # Tamil
    "bn": (0x0980, 0x09FF),  # Bengali (observed leaking in live Gemini output!)
    "hi": (0x0900, 0x097F),  # Devanagari
    "ml": (0x0D00, 0x0D7F),  # Malayalam
    "te": (0x0C00, 0x0C7F),  # Telugu
    "kn": (0x0C80, 0x0CFF),  # Kannada
}

PROTECTED_PATTERNS = [
    ("url", re.compile(r"https?://[^\s)]+", re.IGNORECASE)),
    ("email", re.compile(r"[\w.+-]+@[\w-]+\.[\w.-]+")),
    ("module_code", re.compile(r"\b[A-Z]{2,5}\s?\d{3,5}[A-Z]?\b")),
    ("number", re.compile(r"\d+(?:[.:]\d+)?")),
]


@dataclass
class ValidationReport:
    ok: bool
    issues: List[str] = field(default_factory=list)
    script_counts: Dict[str, int] = field(default_factory=dict)


def count_scripts(text: str) -> Dict[str, int]:
    counts: Dict[str, int] = {"latin": 0}
    for ch in text:
        cp = ord(ch)
        if (0x41 <= cp <= 0x5A) or (0x61 <= cp <= 0x7A):
            counts["latin"] += 1
            continue
        for name, (lo, hi) in SCRIPT_RANGES.items():
            if lo <= cp <= hi:
                counts[name] = counts.get(name, 0) + 1
                break
    return counts


def extract_protected_tokens(text: str) -> List[str]:
    found: List[str] = []
    rest = text
    for _, pattern in PROTECTED_PATTERNS:
        for match in pattern.finditer(rest):
            tok = re.sub(r"\s+", "", match.group(0))
            if tok not in found:
                found.append(tok)
        rest = pattern.sub(" ", rest)
    return found


def validate_output(original: str, translated: str, target_language: str) -> ValidationReport:
    issues: List[str] = []
    if not translated or not translated.strip():
        return ValidationReport(ok=False, issues=["empty_translation"])

    counts = count_scripts(translated)

    # 1. Check for unexpected Indic scripts (e.g., Bengali/Devanagari/Malayalam in Tamil output).
    allowed_indic = {target_language} if target_language in ("si", "ta") else set()
    for script, n in counts.items():
        if script != "latin" and n > 0 and script not in allowed_indic:
            issues.append(f"unexpected_script:{script}({n})")

    # 2. For native-script targets, verify the target script is actually present
    #    (unless the message is purely numbers/URLs).
    if target_language in ("si", "ta"):
        if counts.get(target_language, 0) == 0 and any(ch.isalpha() for ch in original):
            issues.append(f"missing_target_script:{target_language}")

    # 3. For Romanized targets (ta-Latn, si-Latn, en), reject native Indic script leakage.
    if target_language in ("ta-Latn", "si-Latn", "en"):
        if counts.get("latin", 0) == 0 and any(ch.isalpha() for ch in original):
            issues.append("missing_latin_script")

    # 4. Protected academic/factual tokens (URLs, module codes, times, numbers).
    compact = re.sub(r"\s+", "", translated)
    for tok in extract_protected_tokens(original):
        if tok not in compact:
            issues.append(f"missing_token:{tok}")

    return ValidationReport(ok=len(issues) == 0, issues=issues, script_counts=counts)
