# Link To Lanka (L2L) — Tanglish Pretrained Model Evaluation Report

**Scope:** Isolated experimental evaluation inside `model-service/` using **100% synthetic** test data (no private user conversations, no production pipeline modifications, no paid cloud infrastructure provisioned).

---

## 1. Candidate Model Audit (Live Hugging Face Verification)

Metadata below was verified directly via the Hugging Face Hub API ([hf_metadata.json](../model-service/results/hf_metadata.json)) and model cards.

| Model | Architecture & Params | Intended Purpose | Repo Size | License | Dependencies | CPU / GPU Requirements | Key Limitations & Sri Lankan / Jaffna Tamil Fit |
|---|---|---|---:|---|---|---|---|
| **`lebiraja/tamil-tanglish-translit-v2`** | 3+3 char-level pre-LN Transformer (~3.15M) | Tanglish → Tamil script transliteration (noise-robust) | **12.1 MB** (`model.pt`: 12.06 MB) | Apache-2.0 *(Dakshina CC BY-SA 4.0 / Aksharantar CC BY 4.0)* | PyTorch + custom `translit/` package | **CPU-only** (~150 MB RAM, <25 ms/msg) | **Gated repo (`401 GatedRepoError` without `HF_TOKEN` + manual approval).** Word/sentence transliteration only; trained mainly on Indian Tamil (Dakshina/Aksharantar) so Jaffna inflections (`varuvinamo`, `aaguvinam`, `sollalla`) must remain hints, never replacements. |
| **`AI4Bharat/IndicXlit`** | 6+6 Seq2Seq Transformer (~11M) | Bidirectional Roman ↔ Native transliteration (21 Indic languages, **incl. Tamil & Sinhala**) | **261.6 MB** (full repo) | MIT | `fairseq` / `ai4bharat-transliteration` (or `ctranslate2` converted) | **CPU-only** (~350 MB RAM; faster with CTranslate2) | Public (not gated) and covers **both Tamil (`ta`) and Sinhala (`si`)**, making it attractive for unified Singlish+Tanglish transliteration. However, upstream `fairseq` has heavy legacy build issues on Python 3.12+/3.14 Windows; needs a CTranslate2/ONNX export for clean serverless deployment. Trained on Indian Aksharantar corpus. |
| **`AI4Bharat/IndicLID`** | 2-stage: FastText (`FTN`/`FTR`) + `IndicLID-BERT` | Language ID across 47 classes (`tam_Tamil`, `tam_Latn`, `eng_Latn`, etc.) | **~1.4 GB** combined (GitHub release) | MIT | `fasttext` (C++ wheel) + `torch` + `transformers` | **CPU** (~1.8–2.2 GB RAM for full 2-stage) | **Not hosted at `hf.co/AI4Bharat/IndicLID` (`401 Repository Not Found`); weights are on GitHub.** Crucially, it covers 22 Indian languages and **does NOT include Sinhala (`si` / `si-Latn`)**, risking misclassifying Sri Lankan Singlish as another Indian language. Overkill for L2L's 5-language scope. |
| **`vishnu-n/Morgan-Tanglish-v7`** | `paraphrase-multilingual-MiniLM-L12-v2` (~118M, 384-dim) | Tanglish-English code-mixed sentence embeddings / semantic similarity | **465.7 MB** (`model.safetensors`: 448.8 MB) | Apache-2.0 | `sentence-transformers`, `torch` | **CPU-only** (~700 MB–1 GB RAM; **14.7 ms/query** measured) | Public, standard `sentence-transformers`, fast on CPU. **Not a translator or transliterator.** Trained largely on Indian Tanglish social media, so rare Jaffna forms (`varuvinamo`, `vidiyam`) score lower semantically unless paired with lexical (`pg_trgm`) retrieval. |
| **`Timegravity/tamil-lm-2b-instruct`** | `Qwen3.5-2B-Base` (Gated DeltaNet + gated attn, 270k vocab, ~2B) | Tamil/Tanglish instruction LLM & translation | **4,447.2 MB** (~4.45 GB) | Apache-2.0 | `transformers` (latest) + `torch` (or `llama.cpp` GGUF) | **GPU recommended** (or ≥6–8 GB RAM + slow CPU decode unless Q4 quantized) | Too large/slow for lightweight CPU-only Cloud Run; redundant with Gemini API for context-aware translation; lacks Sinhala/Singlish coverage. Better suited for future offline/on-device quantized experiments. |
| **`murai-labs/agaram-2.5b-instruct`** | From-scratch dense `LlamaForCausalLM` (RMSNorm/SwiGLU/RoPE, 64k Tamil BPE, 2.53B) | Tamil/English instruction LLM | **4,824.2 MB** (~4.82 GB) | Apache-2.0 | `transformers` + `torch` (or `llama.cpp` GGUF) | **GPU recommended** (~6 GB BF16 / ~10 GB FP32 RAM) | Too heavy for CPU-only serverless inference and focused on Tamil/English (not Sinhala/Singlish or multi-turn Sri Lankan group context). Not justified as a replacement or sidecar next to Gemini. |

---

## 2. Task-by-Task Suitability Matrix

| Task | Best Fit | Secondary / Optional | Not Suitable | Notes for Sri Lankan & Jaffna Tamil |
|---|---|---|---|---|
| **1. Tanglish language detection** | **Enhanced L2L lexical + morphological suffix detector** (0.02 ms, zero RAM) | Gemini fallback for ambiguous short inputs | `IndicLID` (no Sinhala/Singlish; 1.4 GB), 2B LLMs | Must weight shared words like `machan` neutrally and recognize SL/Jaffna suffixes (`-vinamo`, `-vinam`, `-alla`, `-kku`, `-o`). |
| **2. Tanglish-to-Tamil transliteration** | **`lebiraja/tamil-tanglish-translit-v2`** *(once HF gated access is approved)* OR **`AI4Bharat/IndicXlit` (CTranslate2)** | Gemini-only | `Morgan-Tanglish-v7` (embeddings only), `IndicLID` | **Must wrap with selective token-level guard** so English words, URLs, module codes, times, and proper names are never transliterated. |
| **3. Code-mixed text normalization** | **Selective transliterator + Gemini** (original always preserved) | Gemini-only | Blind full-sentence transliteration | Preserving English/academic tokens (`CS2040`, `lecture`, `https://lms.uom.lk/...`) prevents garbled Tamil phonetics. |
| **4. Semantic expression retrieval** | **Hybrid: `pg_trgm` lexical + `vishnu-n/Morgan-Tanglish-v7`** | `pg_trgm` alone | Transliterators, `IndicLID`, 2B LLMs | Hybrid combines exact Jaffna dialect recall (`pg_trgm`) with paraphrase/cross-lingual recall (`Morgan-Tanglish-v7`). |
| **5. Natural Tanglish generation (outgoing)** | **Google Gemini** (with SL/Jaffna examples + output script validator) | `tamil-lm-2b-instruct` (future offline only) | `lebiraja` (one-way Tanglish→Tamil), `Morgan`, `IndicLID` | Outgoing Tanglish requires Latin-only script validation so Tamil/Sinhala/Bengali characters never leak into `ta-Latn`. |
| **6. Context-aware translation** | **Google Gemini** (central engine, multi-turn + reply + KB RAG) | — | All 6 smaller/single-turn models | Only Gemini handles Sinhala ↔ Tamil ↔ English ↔ Singlish ↔ Tanglish with multi-speaker group context and fact preservation. |

---

## 3. Experimental Pipeline & Measured Results

All experiments ran locally in the isolated virtual environment `model-service/.venv` (Python 3.14, CPU-only `torch 2.15.0+cpu`, `sentence-transformers 6.3.0`) via [run_evaluation.py](../model-service/run_evaluation.py) on 16 synthetic samples ([eval_dataset.py](../model-service/eval_dataset.py)) and a 12-entry expression KB ([kb_expressions.py](../model-service/kb_expressions.py)). Raw outputs are saved in [evaluation_results.json](../model-service/results/evaluation_results.json).

### 3.1 Language Detection (Current Production Baseline vs. Enhanced SL/Jaffna Detector)
| Detector | Accuracy (16 synthetic samples) | Mean Latency | Notable Fixes |
|---|---:|---:|---|
| Current L2L baseline (`language-detection.ts` mirror) | **10 / 16 (62.5%)** | ~0.02 ms | Misclassified `sl_01` (`machan innaikku ... irukko?`) and `edge_01` as `si-Latn` because `machan` was Singlish-only; returned `unknown` on `sl_03` (`poyittu vaaren`), `sl_05` (`engada ... aaguvinam`), `var_04` (`intha notification vanthatah`), `ctx_02` (`sari aagalla`). |
| Enhanced SL/Jaffna lexicon + suffix detector | **16 / 16 (100.0%)** | **0.0229 ms** | Neutral weighting for shared `machan` + SL/Jaffna lexicon & suffix patterns (`-vinamo`, `-alla`, `-kku`, `-itten`, `-iducha`). |

### 3.2 Selective Transliteration Guard & `lebiraja/tamil-tanglish-translit-v2`
- **Model access test:** `lebiraja/tamil-tanglish-translit-v2` returned `401 GatedRepoError` (`load_time_ms: 829.2 ms`) without `HF_TOKEN` + repo approval; the pipeline **gracefully fell back** without crashing.
- **Protected-token preservation (`selective_translit.py`):** **33 / 33 (100.0%)** protected tokens preserved across all incoming Tanglish samples (URLs like `https://lms.uom.lk/cs3012`, module codes `CS2040`, times `10.30am` / `4pm`, proper names `Nimal` / `Kavitha`, and English academic terms `lecture`, `assignment`, `upload`, `deadline`).

### 3.3 Semantic Expression Retrieval (`vishnu-n/Morgan-Tanglish-v7` LIVE on CPU)
Benchmarked on 10 queries (8 Sri Lankan/Jaffna & Tanglish queries + 2 cross-lingual/paraphrase queries) over 12 KB expressions (4 existing seed expressions + 8 SL/Jaffna expressions):

| Retrieval Method | Recall@1 | Recall@3 | Mean CPU Latency | p95 Latency | Behavior |
|---|---:|---:|---:|---:|---|
| Lexical (`pg_trgm` trigram + substring) | 90.0% | 90.0% | <0.1 ms | <0.2 ms | Strong on exact Jaffna variants (`varuvinamo`, `vidiyam`, `sollalla`), misses paraphrases (`q9`: `"finally finished my hard assignment"`). |
| `Morgan-Tanglish-v7` alone (384-dim) | 60.0% | **100.0%** | **14.74 ms** | **19.98 ms** | Captures cross-lingual & paraphrase intent (`q9` → `sl_kb_05` #1 at `0.500`, `seed_01` #2 at `0.305`), but under-ranks unseen Jaffna words (`q1`, `q2`, `q3`) at rank 1. |
| **Hybrid (Lexical + `Morgan-Tanglish-v7`)** | **100.0%** | **100.0%** | **14.74 ms** | **19.98 ms** | **Best of both:** exact dialect hits + paraphrase/semantic recall. |

*(First-run load time was 137.4 s including the one-time 449 MB Hugging Face download; subsequent cached CPU loads take ~1–2 s.)*

### 3.4 Output Script & Protected-Token Validation (`script_validator.py`)
- **5 / 5 (100%)** validation cases passed:
  - Caught Bengali script leakage in Tamil output (`"গ্রুপ சாட்களில்..."` → `unexpected_script:bn(5)`).
  - Caught Tamil script leakage in outgoing Tanglish (`unexpected_script:ta(20)`).
  - Caught dropped module codes and deadlines (`missing_token:SE3020`, `missing_token:11:59`).
  - Allowed clean Tamil/Tanglish messages with preserved English/academic tokens.

### 3.5 Live Gemini-Only vs. Model-Assisted A/B Harness
- Implemented in [gemini_client.py](../model-service/models/gemini_client.py) and wired into [run_evaluation.py](../model-service/run_evaluation.py).
- **Status in this run:** `skipped` because `GEMINI_API_KEY` is stored safely in Supabase Edge Function secrets rather than the local shell environment. To run the live A/B comparison on synthetic samples locally at any time:
  ```powershell
  $env:GEMINI_API_KEY = "<your-key>"
  model-service\.venv\Scripts\python.exe model-service\run_evaluation.py
  ```

---

## 4. Estimated Resource & Cost Profile (Before Any Deployment)

| Deployment Option | Compute / Memory | Added Latency | Est. Monthly Cost (Demo / DevFest Traffic) |
|---|---|---|---|
| **Phase 1 (Zero new infra):** Enhanced SL/Jaffna detector + output script validator + SL/Jaffna KB seed + Gemini prompt improvements in Supabase Edge Functions | Included in Supabase Free Tier | **<1 ms** | **\$0** |
| **Phase 2 (Lightweight CPU Cloud Run):** `Morgan-Tanglish-v7` (449 MB) + optional `lebiraja` (12 MB) or `IndicXlit-CT2` (~60 MB) with `min-instances=0`, 1 vCPU, 2 GiB RAM | Cloud Run CPU-only (scales to zero) | **~20–50 ms** warm (~3–5 s cold start) | **\$0 – \$5/mo** (fits within Cloud Run free tier for demo volume) |
| **Not Recommended Now:** `tamil-lm-2b-instruct` or `agaram-2.5b-instruct` | 4.5–4.8 GB weights; GPU or high-RAM CPU | 500 ms – 4 s+ on CPU | \$30–\$150+/mo if kept warm |

---

## 5. Recommended Hybrid Architecture (Phased Rollout)

```mermaid
flowchart LR
    A["Original Message<br/>(preserved intact)"] --> B["Enhanced SL/Jaffna<br/>Language Detector<br/>(Edge Function, 0.02 ms)"]
    B --> C["Selective Token Guard<br/>(keeps English, URLs,<br/>codes, times, names)"]
    C -->|"Optional CPU Sidecar<br/>(graceful fallback)"| D["Transliterator Hint<br/>(lebiraja or IndicXlit-CT2)"]
    A --> E["Hybrid KB Retrieval<br/>(pg_trgm + Morgan-Tanglish-v7)"]
    A --> F["Conversation Context<br/>(reply + last 5 msgs)"]
    A & D & E & F --> G["Google Gemini<br/>(Structured JSON Translation)"]
    G --> H["Output Script &<br/>Protected-Token Validator<br/>(auto-retry once on leak)"]
    H --> I["Save Translation +<br/>Supabase Realtime"]
```

### Recommended Order of Integration (After Your Approval)
1. **Immediate, zero-cost wins (no Cloud Run needed):**
   - Port the enhanced Sri Lankan/Jaffna language detector (`language_detector_eval.py`) into `supabase/functions/_shared/language-detection.ts`.
   - Port the output script validator (`script_validator.py`) into `supabase/functions/_shared/translation-validation.ts` to eliminate Bengali/wrong-script leakage.
   - Add Sri Lankan & Jaffna Tamil conversational expressions to `linguistic_expressions` (marked `unverified` until native-speaker review) and add Sri Lankan Tamil guidance to the Gemini system prompt.
2. **Optional specialized model sidecar (only if you want live Hugging Face inference for DevFest):**
   - Host **`vishnu-n/Morgan-Tanglish-v7`** (for hybrid semantic KB retrieval) and either **`lebiraja/tamil-tanglish-translit-v2`** (after requesting HF gated access + setting `HF_TOKEN`) or a CTranslate2-exported **`AI4Bharat/IndicXlit`** (covers both Tamil & Sinhala, MIT, ungated) in a single lightweight CPU Cloud Run container behind `MODEL_SERVICE_URL` + `MODEL_SERVICE_TOKEN`, keeping full graceful fallback to Gemini-only on timeout or error.
3. **Skip for now:** `AI4Bharat/IndicLID` (lacks Sinhala/Singlish, 1.4 GB, GitHub-only), `Timegravity/tamil-lm-2b-instruct` (4.45 GB), and `murai-labs/agaram-2.5b-instruct` (4.82 GB).
