"""
Semantic expression retrieval benchmark using vishnu-n/Morgan-Tanglish-v7
compared against a character-trigram / substring lexical baseline (mirroring pg_trgm).
"""

import time
from dataclasses import dataclass
from typing import Dict, List, Set, Tuple

import numpy as np

from kb_expressions import EXPRESSION_KB, KBExpression, RETRIEVAL_QUERIES


def _trigrams(text: str) -> Set[str]:
    s = f"  {text.lower().strip()}  "
    return {s[i : i + 3] for i in range(max(0, len(s) - 2))}


def lexical_score(query: str, expr: KBExpression) -> float:
    """Approximates PostgreSQL pg_trgm word_similarity + exact substring match."""
    q = query.lower().strip()
    q_tri = _trigrams(q)
    best = 0.0
    for variant in [expr.expression, *expr.variants]:
        v = variant.lower().strip()
        if not v:
            continue
        if v in q:
            return 1.0
        v_tri = _trigrams(v)
        if not v_tri:
            continue
        overlap = len(q_tri & v_tri) / len(v_tri)
        if overlap > best:
            best = overlap
    return best


def lexical_retrieve(query: str, top_k: int = 3) -> List[Tuple[KBExpression, float]]:
    scored = [(expr, lexical_score(query, expr)) for expr in EXPRESSION_KB]
    scored.sort(key=lambda x: x[1], reverse=True)
    return scored[:top_k]


@dataclass
class RetrievalBenchmarkResult:
    model_id: str
    load_time_ms: float
    embedding_dim: int
    lexical_recall_at_1: float
    lexical_recall_at_3: float
    semantic_recall_at_1: float
    semantic_recall_at_3: float
    hybrid_recall_at_1: float
    hybrid_recall_at_3: float
    mean_query_latency_ms: float
    p95_query_latency_ms: float
    per_query: List[Dict]


class MorganRetriever:
    MODEL_ID = "vishnu-n/Morgan-Tanglish-v7"

    def __init__(self, cache_dir: str | None = None):
        from sentence_transformers import SentenceTransformer

        t0 = time.perf_counter()
        self.model = SentenceTransformer(
            self.MODEL_ID,
            device="cpu",
            cache_folder=cache_dir,
        )
        self.load_time_ms = (time.perf_counter() - t0) * 1000.0
        self.kb = EXPRESSION_KB
        self.kb_texts = [e.search_document() for e in self.kb]
        self.kb_embeddings = self.model.encode(
            self.kb_texts,
            normalize_embeddings=True,
            convert_to_numpy=True,
        )
        self.embedding_dim = int(self.kb_embeddings.shape[1])

    def retrieve(self, query: str, top_k: int = 3) -> Tuple[List[Tuple[KBExpression, float]], float]:
        t0 = time.perf_counter()
        q_emb = self.model.encode(
            [query],
            normalize_embeddings=True,
            convert_to_numpy=True,
        )[0]
        sims = self.kb_embeddings @ q_emb
        latency_ms = (time.perf_counter() - t0) * 1000.0
        order = np.argsort(-sims)[:top_k]
        return [(self.kb[int(i)], float(sims[int(i)])) for i in order], latency_ms

    def hybrid_retrieve(self, query: str, top_k: int = 3) -> Tuple[List[Tuple[KBExpression, float]], float]:
        """Combines exact/trigram lexical score with Morgan-Tanglish-v7 cosine similarity."""
        t0 = time.perf_counter()
        q_emb = self.model.encode(
            [query],
            normalize_embeddings=True,
            convert_to_numpy=True,
        )[0]
        sims = self.kb_embeddings @ q_emb
        latency_ms = (time.perf_counter() - t0) * 1000.0
        combined = []
        for idx, expr in enumerate(self.kb):
            lex = lexical_score(query, expr)
            sem = float(sims[idx])
            score = 0.55 * lex + 0.45 * sem if lex >= 0.6 else 0.25 * lex + 0.75 * sem
            combined.append((expr, score))
        combined.sort(key=lambda x: x[1], reverse=True)
        return combined[:top_k], latency_ms

    def run_benchmark(self) -> RetrievalBenchmarkResult:
        lex_r1 = lex_r3 = sem_r1 = sem_r3 = hyb_r1 = hyb_r3 = 0
        latencies: List[float] = []
        per_query: List[Dict] = []

        for qid, query, expected in RETRIEVAL_QUERIES:
            expected_set = set(expected)
            lex = lexical_retrieve(query, top_k=3)
            sem, lat = self.retrieve(query, top_k=3)
            hyb, _ = self.hybrid_retrieve(query, top_k=3)
            latencies.append(lat)

            lex_ids = [e.id for e, _ in lex]
            sem_ids = [e.id for e, _ in sem]
            hyb_ids = [e.id for e, _ in hyb]

            lex_r1 += int(lex_ids[0] in expected_set)
            lex_r3 += int(bool(set(lex_ids) & expected_set))
            sem_r1 += int(sem_ids[0] in expected_set)
            sem_r3 += int(bool(set(sem_ids) & expected_set))
            hyb_r1 += int(hyb_ids[0] in expected_set)
            hyb_r3 += int(bool(set(hyb_ids) & expected_set))

            per_query.append(
                {
                    "id": qid,
                    "query": query,
                    "expected": expected,
                    "lexical_top3": [(e.id, round(s, 3)) for e, s in lex],
                    "semantic_top3": [(e.id, round(s, 3)) for e, s in sem],
                    "hybrid_top3": [(e.id, round(s, 3)) for e, s in hyb],
                    "latency_ms": round(lat, 2),
                }
            )

        n = len(RETRIEVAL_QUERIES)
        return RetrievalBenchmarkResult(
            model_id=self.MODEL_ID,
            load_time_ms=round(self.load_time_ms, 1),
            embedding_dim=self.embedding_dim,
            lexical_recall_at_1=round(lex_r1 / n, 3),
            lexical_recall_at_3=round(lex_r3 / n, 3),
            semantic_recall_at_1=round(sem_r1 / n, 3),
            semantic_recall_at_3=round(sem_r3 / n, 3),
            hybrid_recall_at_1=round(hyb_r1 / n, 3),
            hybrid_recall_at_3=round(hyb_r3 / n, 3),
            mean_query_latency_ms=round(float(np.mean(latencies)), 2),
            p95_query_latency_ms=round(float(np.percentile(latencies, 95)), 2),
            per_query=per_query,
        )
