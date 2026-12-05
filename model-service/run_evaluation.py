r"""
Main reproducible evaluation runner for Link To Lanka (L2L) Tanglish models.

Runs completely isolated inside model-service/.
Does NOT touch production Supabase DB, Edge Functions, or Flutter frontend.

Usage:
    model-service\.venv\Scripts\python.exe model-service\run_evaluation.py
    # Optional live Gemini A/B comparison (synthetic samples only):
    $env:GEMINI_API_KEY="..."; model-service\.venv\Scripts\python.exe model-service\run_evaluation.py
"""

import json
import sys
import time
from dataclasses import asdict
from pathlib import Path

ROOT = Path(__file__).resolve().parent
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from eval_dataset import EVAL_SAMPLES
from language_detector_eval import run_detection_benchmark
from models.gemini_client import is_gemini_configured, translate_with_gemini
from models.lebiraja_translit import LebirajaTransliterator
from models.morgan_retriever import MorganRetriever
from script_validator import validate_output
from selective_translit import selective_transliterate


def run_script_validator_tests():
    """Verify output script validation catches real failure modes."""
    cases = [
        (
            "bengali_leak_in_tamil",
            "okkatama messages hariyata enawada group chat wala",
            "গ্রুপ சாட்களில் எல்லா மெசேஜ்களும் சரியாக வருகிறதா?",
            "ta",
            False,
        ),
        (
            "clean_tamil_with_english_terms",
            "machan innaikku 10.30am lecture irukko? CS2040 class cancel aayiducha?",
            "மச்சான் இன்னைக்கு 10.30am lecture இருக்கோ? CS2040 class cancel ஆயிடுச்சா?",
            "ta",
            True,
        ),
        (
            "missing_module_code_and_time",
            "Please submit the SE3020 report before Friday 11:59 PM.",
            "Report ah Friday ku munnadi submit pannunga.",
            "ta-Latn",
            False,
        ),
        (
            "clean_outgoing_tanglish",
            "Please submit the SE3020 report before Friday 11:59 PM.",
            "SE3020 report ah Friday 11:59 PM ku munnadi submit pannunga.",
            "ta-Latn",
            True,
        ),
        (
            "tamil_script_leaked_into_tanglish",
            "Machan ada lecture eka naha.",
            "மச்சான் இன்னைக்கு lecture இல்ல.",
            "ta-Latn",
            False,
        ),
    ]
    results = []
    passed = 0
    for name, orig, trans, target, expected_ok in cases:
        rep = validate_output(orig, trans, target)
        ok = rep.ok == expected_ok
        passed += int(ok)
        results.append(
            {
                "case": name,
                "expected_ok": expected_ok,
                "actual_ok": rep.ok,
                "issues": rep.issues,
                "test_passed": ok,
            }
        )
    return {"passed": passed, "total": len(cases), "cases": results}


def main():
    print("=== Link To Lanka (L2L) Tanglish Model Evaluation ===\n")
    report = {}

    # 1. Language detection benchmark
    print("[1/5] Running language detection benchmark (baseline vs enhanced SL/Jaffna)...")
    det = run_detection_benchmark(EVAL_SAMPLES)
    report["language_detection"] = asdict(det)
    print(
        f"  Baseline accuracy: {det.baseline_correct}/{det.total} ({det.baseline_accuracy:.1%}) | "
        f"Enhanced SL accuracy: {det.enhanced_correct}/{det.total} ({det.enhanced_accuracy:.1%}) | "
        f"Mean latency: {det.mean_latency_ms:.4f} ms"
    )

    # 2. lebiraja/tamil-tanglish-translit-v2 + selective token-level guard
    print("\n[2/5] Testing lebiraja/tamil-tanglish-translit-v2 & selective transliteration guard...")
    lebi = LebirajaTransliterator(cache_dir=str(ROOT / ".cache"))
    print(f"  lebiraja available: {lebi.status.available} (reason={lebi.status.fallback_reason})")

    incoming_ta = [s for s in EVAL_SAMPLES if s.source_language == "ta-Latn"]
    protected_total = 0
    protected_kept = 0
    selective_samples = []
    t0 = time.perf_counter()
    for s in incoming_ta:
        res = selective_transliterate(s.text, lebi.transliterate_word)
        for tok in s.protected_tokens:
            protected_total += 1
            if tok in res.hint_text:
                protected_kept += 1
        selective_samples.append(
            {
                "id": s.id,
                "original": s.text,
                "hint": res.hint_text,
                "preserved_tokens": res.preserved_tokens,
                "translit_candidates_count": len(res.transliterated_tokens),
            }
        )
    translit_ms = (time.perf_counter() - t0) * 1000.0
    report["transliteration"] = {
        "lebiraja_status": asdict(lebi.status),
        "protected_token_preservation": f"{protected_kept}/{protected_total}",
        "protected_preservation_rate": round(protected_kept / max(protected_total, 1), 3),
        "mean_sample_latency_ms": round(translit_ms / max(len(incoming_ta), 1), 2),
        "samples": selective_samples[:5],
    }
    print(
        f"  Protected tokens preserved: {protected_kept}/{protected_total} "
        f"({protected_kept / max(protected_total, 1):.1%})"
    )

    # 3. Morgan-Tanglish-v7 live CPU semantic retrieval benchmark
    print("\n[3/5] Loading vishnu-n/Morgan-Tanglish-v7 on CPU and benchmarking semantic KB retrieval...")
    try:
        retriever = MorganRetriever(cache_dir=str(ROOT / ".cache"))
        rag = retriever.run_benchmark()
        report["morgan_retrieval"] = asdict(rag)
        print(
            f"  Loaded in {rag.load_time_ms} ms (dim={rag.embedding_dim}) | "
            f"Mean query latency: {rag.mean_query_latency_ms} ms (p95={rag.p95_query_latency_ms} ms)"
        )
        print(
            f"  Lexical  R@1={rag.lexical_recall_at_1:.1%}, R@3={rag.lexical_recall_at_3:.1%}\n"
            f"  Morgan   R@1={rag.semantic_recall_at_1:.1%}, R@3={rag.semantic_recall_at_3:.1%}\n"
            f"  Hybrid   R@1={rag.hybrid_recall_at_1:.1%}, R@3={rag.hybrid_recall_at_3:.1%}"
        )
    except Exception as exc:
        retriever = None
        report["morgan_retrieval"] = {"error": f"{type(exc).__name__}: {exc}"}
        print(f"  Morgan-Tanglish-v7 failed gracefully: {exc}")

    # 4. Output script validation benchmark
    print("\n[4/5] Running output script & protected-token validator tests...")
    val_summary = run_script_validator_tests()
    report["script_validation"] = val_summary
    print(f"  Validator tests passed: {val_summary['passed']}/{val_summary['total']}")

    # 5. Gemini-only vs Model-assisted A/B comparison (optional if GEMINI_API_KEY is set)
    print("\n[5/5] Checking Gemini A/B evaluation...")
    if not is_gemini_configured():
        report["gemini_ab"] = {
            "status": "skipped",
            "reason": "GEMINI_API_KEY not set in local environment (kept safely in Supabase secrets).",
        }
        print("  Skipped live Gemini calls (GEMINI_API_KEY not set locally). Set $env:GEMINI_API_KEY to run live A/B.")
    else:
        ab_rows = []
        for s in EVAL_SAMPLES[:8]:
            base = translate_with_gemini(s.text, s.target_language, s.context)
            hint = None
            if s.source_language == "ta-Latn" and lebi.status.available:
                hint = selective_transliterate(s.text, lebi.transliterate_word).hint_text
            exprs = []
            if retriever is not None:
                hits, _ = retriever.hybrid_retrieve(s.text, top_k=2)
                exprs = [
                    {
                        "expression": e.expression,
                        "meaning": e.intended_meaning,
                        "english": e.english_meaning,
                        "status": e.verification_status,
                    }
                    for e, score in hits
                    if score >= 0.45
                ]
            assisted = translate_with_gemini(
                s.text,
                s.target_language,
                s.context,
                translit_hint=hint,
                retrieved_expressions=exprs,
            )
            ab_rows.append(
                {
                    "id": s.id,
                    "original": s.text,
                    "target": s.target_language,
                    "gemini_only": asdict(base),
                    "model_assisted": asdict(assisted),
                }
            )
        report["gemini_ab"] = {"status": "completed", "rows": ab_rows}
        print(f"  Completed live Gemini A/B on {len(ab_rows)} synthetic samples.")

    out_path = ROOT / "results" / "evaluation_results.json"
    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_text(json.dumps(report, indent=2, ensure_ascii=False), encoding="utf-8")
    print(f"\nSaved results to: {out_path}")


if __name__ == "__main__":
    main()
