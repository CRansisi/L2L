"""
Expression knowledge base for semantic retrieval benchmarking with Morgan-Tanglish-v7.

Includes:
  - The 4 starter entries from supabase/migrations/20261204000003_seed_linguistic_knowledge.sql
  - Synthetic Sri Lankan Tamil / Jaffna Tamil & Tanglish student expressions
    (all marked 'unverified' until native-speaker review, matching L2L policy).
"""

from dataclasses import dataclass
from typing import List


@dataclass(frozen=True)
class KBExpression:
    id: str
    expression: str
    language: str
    variants: List[str]
    intended_meaning: str
    english_meaning: str
    tone: str
    usage_context: str
    verification_status: str = "unverified"

    def search_document(self) -> str:
        """Compact text embedded for semantic retrieval."""
        return (
            f"{self.expression} | variants: {', '.join(self.variants)} | "
            f"meaning: {self.intended_meaning} ({self.usage_context})"
        )


EXPRESSION_KB: List[KBExpression] = [
    # --- Existing 4 seed records from migration 20261204000003 ---
    KBExpression(
        id="seed_01",
        expression="වැඩේ ගොඩ දැම්මා",
        language="si",
        variants=["wade goda damma", "wada goda damma", "mn wade goda damma", "mama wade goda damma"],
        intended_meaning="Successfully completed or managed a task, often after difficulty.",
        english_meaning="I managed to get it done",
        tone="informal",
        usage_context="Finishing an assignment, project or difficult task.",
    ),
    KBExpression(
        id="seed_02",
        expression="මචං",
        language="si",
        variants=["machan", "machang", "machn", "machi"],
        intended_meaning="Informal friendly address between peers, like 'bro' or 'dude'.",
        english_meaning="bro / dude",
        tone="informal",
        usage_context="Addressing a friend or classmate.",
    ),
    KBExpression(
        id="seed_03",
        expression="ela",
        language="si-Latn",
        variants=["ela", "elaa", "elama"],
        intended_meaning="Slang for 'great / awesome / cool'.",
        english_meaning="awesome / great",
        tone="informal",
        usage_context="Reacting positively to news or plans.",
    ),
    KBExpression(
        id="seed_04",
        expression="semma",
        language="ta-Latn",
        variants=["semma", "sema", "semmaya"],
        intended_meaning="Tamil slang meaning 'excellent / awesome'.",
        english_meaning="awesome / excellent",
        tone="informal",
        usage_context="Praising something.",
    ),
    # --- Additional synthetic Sri Lankan / Jaffna Tamil & Tanglish entries ---
    KBExpression(
        id="sl_kb_01",
        expression="போயிட்டு வாறேன்",
        language="ta",
        variants=["poyittu vaaren", "poitu varen", "poyitu varen"],
        intended_meaning="Polite Sri Lankan/Tamil way of saying goodbye ('I will go and return').",
        english_meaning="I'm heading off / see you later",
        tone="polite/everyday",
        usage_context="Leaving a group, class, or conversation.",
    ),
    KBExpression(
        id="sl_kb_02",
        expression="வருவீனமோ",
        language="ta",
        variants=["varuvinamo", "varuveenamo", "varuvinam"],
        intended_meaning="Sri Lankan / Jaffna Tamil polite/plural future question ('Will you/they come?').",
        english_meaning="Will you come? / Will they come?",
        tone="conversational",
        usage_context="Asking classmates or elders about attending a lecture or event.",
    ),
    KBExpression(
        id="sl_kb_03",
        expression="விடியம்",
        language="ta",
        variants=["vidiyam", "vidiya", "vidiyala"],
        intended_meaning="Sri Lankan Tamil word for 'morning / early morning'.",
        english_meaning="morning",
        tone="everyday",
        usage_context="Scheduling morning lectures, labs, or meetings.",
    ),
    KBExpression(
        id="sl_kb_04",
        expression="சொல்லல்ல",
        language="ta",
        variants=["sollalla", "sollala", "ondrum sollalla", "onnum sollala"],
        intended_meaning="Did not say / did not inform (Sri Lankan Tamil '-alla' negation).",
        english_meaning="didn't say / didn't tell",
        tone="conversational",
        usage_context="Explaining that someone did not share an announcement or update.",
    ),
    KBExpression(
        id="sl_kb_05",
        expression="ஒரு வழியா முடிச்சிட்டேன்",
        language="ta",
        variants=["oru vazhiyaa mudichitten", "oru valiya mudichiten", "mudinjiduchu", "mudinchiduchu"],
        intended_meaning="Finally managed to finish a difficult task or assignment.",
        english_meaning="finally finished it",
        tone="informal",
        usage_context="Completing an assignment, lab, or exam.",
    ),
    KBExpression(
        id="sl_kb_06",
        expression="எங்கட",
        language="ta",
        variants=["engada", "engada group", "ungada"],
        intended_meaning="Sri Lankan / Jaffna Tamil possessive pronoun ('our' / 'your').",
        english_meaning="our / your",
        tone="conversational",
        usage_context="Referring to our team, group project, or class.",
    ),
    KBExpression(
        id="sl_kb_07",
        expression="புரியல",
        language="ta",
        variants=["puriyala", "puriyalla", "enakku puriyala", "vilangalla"],
        intended_meaning="Do not understand (includes Jaffna Tamil 'vilangalla').",
        english_meaning="I don't understand",
        tone="conversational",
        usage_context="Asking for help with a lecture topic or assignment.",
    ),
    KBExpression(
        id="sl_kb_08",
        expression="இருக்கோ",
        language="ta",
        variants=["irukko", "irukka", "thiyenawada"],
        intended_meaning="Sri Lankan/Jaffna Tamil question form asking whether something exists or is scheduled.",
        english_meaning="is there / do we have",
        tone="conversational",
        usage_context="Asking if a lecture, lab, or meeting is taking place.",
    ),
]


# Synthetic retrieval test queries -> expected KB expression id(s)
RETRIEVAL_QUERIES = [
    ("q1", "neenga naalaikku campus ku varuvinamo?", ["sl_kb_02"]),
    ("q2", "vidiyam 8 manikku lab irukko?", ["sl_kb_03", "sl_kb_08"]),
    ("q3", "avan enakku ondrum sollalla", ["sl_kb_04"]),
    ("q4", "nan poyittu vaaren machan", ["sl_kb_01", "seed_02"]),
    ("q5", "oru vazhiyaa DBMS assignment mudichitten", ["sl_kb_05"]),
    ("q6", "enakku intha topic konjam kooda vilangalla", ["sl_kb_07"]),  # paraphrase/dialect!
    ("q7", "engada team la 4 members irukku", ["sl_kb_06"]),
    ("q8", "semma presentation da!", ["seed_04"]),
    ("q9", "finally finished my hard assignment", ["sl_kb_05", "seed_01"]),  # cross-lingual semantic!
    ("q10", "early morning class at 8am", ["sl_kb_03"]),  # cross-lingual semantic!
]
