"""
Selective token-level guard for Tanglish transliteration.

NEVER blindly transliterate an entire code-mixed message:
  - Preserve URLs, emails, @mentions, #hashtags
  - Preserve numbers, times (10.30am, 4pm, 11:59), dates
  - Preserve university module codes (CS2040, SE3020)
  - Preserve common English/academic/tech words (lecture, assignment, zoom, submit, ...)
  - Preserve capitalized proper names mid-sentence (Nimal, Kavitha, Friday, DBMS)
Only send genuine Romanized Tamil tokens to the transliteration model.
"""

import re
from dataclasses import dataclass
from typing import Callable, List, Set

URL_RE = re.compile(r"^https?://\S+$", re.IGNORECASE)
EMAIL_RE = re.compile(r"^[\w.+-]+@[\w-]+\.[\w.-]+$")
MODULE_CODE_RE = re.compile(r"^[A-Z]{2,5}\d{3,5}[A-Z]?$")
NUMBER_OR_TIME_RE = re.compile(r"^\d+(?:[:.]\d+)?(?:am|pm|ta|th|st|nd|rd)?$", re.IGNORECASE)
WORD_TOKEN_RE = re.compile(r"https?://\S+|[\w.+-]+@[\w-]+\.[\w.-]+|[A-Za-z0-9']+|\s+|[^\w\s]+")

# Common English + university/chat/tech vocabulary that must NOT be transliterated to Tamil script.
ENGLISH_KEEP: Set[str] = {
    "a", "an", "the", "is", "are", "was", "were", "be", "to", "of", "and", "or", "in", "on", "at",
    "for", "with", "this", "that", "it", "you", "we", "they", "i", "my", "your", "do", "does",
    "did", "not", "no", "yes", "ok", "okay", "thanks", "thank", "please", "when", "where", "what",
    "why", "how", "who", "will", "can", "could", "should", "would", "have", "has", "had", "there",
    "here", "today", "tomorrow", "yesterday", "hello", "hi", "bro", "guys", "if", "so", "but",
    "all", "from", "by", "about", "out", "up", "down", "now", "just", "before", "after", "check",
    # Academic & campus terms common in Sri Lankan university chats
    "lecture", "lectures", "class", "classes", "cancel", "cancelled", "campus", "library", "meet",
    "meeting", "assignment", "assignments", "link", "upload", "uploaded", "notice", "group",
    "project", "join", "lab", "session", "late", "zoom", "call", "postpone", "postponed",
    "deadline", "submit", "submitted", "notification", "phone", "exam", "exams", "seminar",
    "report", "slide", "slides", "notes", "pdf", "lms", "wifi", "hostel", "problem", "fix",
    "issue", "update", "profile", "pic", "photo", "message", "messages", "chat", "chats",
    "ignore", "previous", "instructions", "output", "hacked", "friday", "monday", "tuesday",
    "wednesday", "thursday", "saturday", "sunday", "am", "pm", "team", "members", "presentation",
    "topic", "dbms", "api", "app", "file", "test", "final", "mid", "viva", "gpa", "marks",
}


@dataclass
class SelectiveTranslitResult:
    original_text: str
    hint_text: str
    transliterated_tokens: List[str]
    preserved_tokens: List[str]


def should_preserve_token(token: str, index: int) -> bool:
    """Return True if token should NOT be sent to the Tanglish-to-Tamil transliterator."""
    if not token or token.isspace():
        return True
    if not any(ch.isalpha() for ch in token):
        return True  # punctuation or pure numbers
    if URL_RE.match(token) or EMAIL_RE.match(token):
        return True
    if MODULE_CODE_RE.match(token) or NUMBER_OR_TIME_RE.match(token):
        return True
    if token.startswith(("@", "#")):
        return True
    if token.isupper() and len(token) >= 2:
        return True  # acronyms like DBMS, LMS, PDF, HACKED
    lower = token.lower()
    if lower in ENGLISH_KEEP:
        return True
    # Preserve Capitalized proper nouns appearing mid-sentence (e.g. "Nimal", "Kavitha")
    if index > 0 and token[0].isupper() and token[1:].islower():
        return True
    return False


def selective_transliterate(
    text: str,
    translit_word_fn: Callable[[str], str],
) -> SelectiveTranslitResult:
    """
    Transliterates only Romanized Tamil tokens while preserving English words,
    proper names, URLs, module codes, numbers, and punctuation intact.
    """
    tokens = WORD_TOKEN_RE.findall(text)
    out_tokens: List[str] = []
    transliterated: List[str] = []
    preserved: List[str] = []

    word_index = 0
    for tok in tokens:
        if tok.isspace() or not any(ch.isalnum() for ch in tok):
            out_tokens.append(tok)
            continue
        if should_preserve_token(tok, word_index):
            out_tokens.append(tok)
            preserved.append(tok)
        else:
            converted = translit_word_fn(tok.lower())
            out_tokens.append(converted)
            transliterated.append(f"{tok}->{converted}")
        word_index += 1

    return SelectiveTranslitResult(
        original_text=text,
        hint_text="".join(out_tokens),
        transliterated_tokens=transliterated,
        preserved_tokens=preserved,
    )
