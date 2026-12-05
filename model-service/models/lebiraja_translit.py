"""
Wrapper for lebiraja/tamil-tanglish-translit-v2 with graceful fallback.

Note: lebiraja/tamil-tanglish-translit-v2 is a gated Hugging Face repository.
If HF_TOKEN is not set or access has not been approved, this wrapper catches
GatedRepoError cleanly and reports fallback status without crashing the pipeline.
"""

import os
import sys
import time
from dataclasses import dataclass
from pathlib import Path
from typing import Optional

from huggingface_hub import hf_hub_download
from huggingface_hub.errors import GatedRepoError, HfHubHTTPError


@dataclass
class TranslitStatus:
    available: bool
    model_id: str
    load_time_ms: float
    fallback_reason: Optional[str] = None


class LebirajaTransliterator:
    MODEL_ID = "lebiraja/tamil-tanglish-translit-v2"

    def __init__(self, cache_dir: str = "model-service/.cache"):
        self.cache_dir = cache_dir
        self._transliterator = None
        self.status = self._try_load()

    def _try_load(self) -> TranslitStatus:
        token = os.environ.get("HF_TOKEN") or os.environ.get("HUGGING_FACE_HUB_TOKEN")
        t0 = time.perf_counter()
        try:
            files = [
                "model.pt",
                "translit/__init__.py",
                "translit/data.py",
                "translit/decode.py",
                "translit/infer.py",
                "translit/models.py",
            ]
            local_paths = {}
            for fname in files:
                local_paths[fname] = hf_hub_download(
                    repo_id=self.MODEL_ID,
                    filename=fname,
                    token=token,
                    cache_dir=self.cache_dir,
                )
            repo_root = str(Path(local_paths["model.pt"]).parent)
            if repo_root not in sys.path:
                sys.path.insert(0, repo_root)
            from translit.infer import Transliterator  # type: ignore

            self._transliterator = Transliterator.load(local_paths["model.pt"])
            return TranslitStatus(
                available=True,
                model_id=self.MODEL_ID,
                load_time_ms=round((time.perf_counter() - t0) * 1000.0, 1),
            )
        except GatedRepoError:
            return TranslitStatus(
                available=False,
                model_id=self.MODEL_ID,
                load_time_ms=round((time.perf_counter() - t0) * 1000.0, 1),
                fallback_reason="gated_repo_requires_hf_token_and_approval",
            )
        except (HfHubHTTPError, Exception) as exc:
            return TranslitStatus(
                available=False,
                model_id=self.MODEL_ID,
                load_time_ms=round((time.perf_counter() - t0) * 1000.0, 1),
                fallback_reason=f"{type(exc).__name__}: {str(exc)[:140]}",
            )

    def transliterate_word(self, word: str) -> str:
        """Transliterates one Romanized Tamil token, or returns original token on fallback."""
        if not self._transliterator:
            return word
        try:
            out = self._transliterator.sentence(word)
            return out.strip() if isinstance(out, str) and out.strip() else word
        except Exception:
            return word
