"""Inspects live Hugging Face metadata for the 6 candidate models and inspects lebiraja checkpoint keys."""

import json
from pathlib import Path
from huggingface_hub import HfApi, hf_hub_download
import torch

MODELS = [
    "lebiraja/tamil-tanglish-translit-v2",
    "AI4Bharat/IndicXlit",
    "AI4Bharat/IndicLID",
    "vishnu-n/Morgan-Tanglish-v7",
    "Timegravity/tamil-lm-2b-instruct",
    "murai-labs/agaram-2.5b-instruct",
]

api = HfApi()
summary = []
for repo_id in MODELS:
    try:
        info = api.model_info(repo_id, files_metadata=True)
        files = [
            {"rfilename": s.rfilename, "size_mb": round((s.size or 0) / (1024 * 1024), 2)}
            for s in (info.siblings or [])
        ]
        total_mb = round(sum((s.size or 0) for s in (info.siblings or [])) / (1024 * 1024), 2)
        summary.append(
            {
                "repo_id": repo_id,
                "pipeline_tag": info.pipeline_tag,
                "library_name": info.library_name,
                "license": (info.card_data.license if info.card_data else None),
                "downloads": info.downloads,
                "total_repo_mb": total_mb,
                "files": files[:12],
            }
        )
    except Exception as exc:
        summary.append({"repo_id": repo_id, "error": str(exc)})

out_dir = Path("model-service/results")
out_dir.mkdir(parents=True, exist_ok=True)
(out_dir / "hf_metadata.json").write_text(json.dumps(summary, indent=2), encoding="utf-8")
print(json.dumps(summary, indent=2))

# Inspect lebiraja/tamil-tanglish-translit-v2 checkpoint structure
lebi = next((m for m in summary if m["repo_id"] == "lebiraja/tamil-tanglish-translit-v2"), None)
if lebi and "files" in lebi:
    pt_files = [f["rfilename"] for f in lebi["files"] if f["rfilename"].endswith(".pt")]
    if pt_files:
        local_pt = hf_hub_download(
            repo_id="lebiraja/tamil-tanglish-translit-v2",
            filename=pt_files[0],
            cache_dir="model-service/.cache",
        )
        ckpt = torch.load(local_pt, map_location="cpu", weights_only=False)
        print("\n=== lebiraja checkpoint ===")
        if isinstance(ckpt, dict):
            print("keys:", list(ckpt.keys()))
            for k, v in ckpt.items():
                if k == "model" and isinstance(v, dict):
                    print(f"  model state_dict entries: {len(v)}, sample keys: {list(v.keys())[:10]}")
                elif isinstance(v, dict):
                    print(f"  {k}: dict(len={len(v)}), sample={list(v.items())[:8]}")
                else:
                    print(f"  {k}: {type(v).__name__} = {repr(v)[:200]}")
