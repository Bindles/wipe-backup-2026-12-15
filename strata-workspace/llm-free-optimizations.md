# LLM Optimization: Dual-Metric System + Free Techniques

## Part 1: The Metric System Tested

### VPM (VRAM Per Mega-token) — Hardware Burden
```
VPM = VRAM_required_GB × (1 / generation_speed_tokens_per_sec) × 3600
```
*Interpretation: how many GB-hours of memory you burn to produce 1M tokens.* Lower is better.

### WI Score (Worth-It) — Spectrum of Pursuit, 0→10
Balances three factors: **Gain** (impact), **Cost** (engineering effort), **Broadness** (who benefits).

| Score | Label       | Decision Rule                                      |
|-------|-------------|----------------------------------------------------|
| 9-10  | Essential   | Do it now. No-brainer for anyone running LLMs locally. |
| 7-8   | Strong      | Should bother. High ROI, reasonable effort.         |
| 5-6   | Worth It    | Good when circumstances call for it.                |
| 3-4   | Maybe       | Low payoff vs complexity. Only if curious.          |
| 0-2   | Skip        | Niche edge case or broken promise.                  |

### Full Comparison Matrix

| Technique                          | VPM Reduction | WI Score | Verdict                                    |
|------------------------------------|:-------------:|----------|--------------------------------------------|
| **Temperature tuning (0.3→0.7)**    | —             | **9.5**  | *Essential* — zero effort, real quality gain for chat |
| **Prompt templates**               | —             | **10**   | *Essential* — wrong template = garbage output every time |
| **Right model file (Q8 vs Q4)**    | Medium        | **9.0**  | *Essential* — see deep dive below          |
| **Context trimming / summarizing** | High          | **7.5**  | *Strong* — frees huge KV cache with no quality loss on most tasks |
| **max_tokens tuning**              | Medium        | **8.0**  | *Strong* — cuts compute 3-4× when answers are short |
| **FlashAttention enablement**      | Low-Medium    | **8.5**  | *Essential* — built into modern backends, often needs no config at all |
| **KV cache quantization**          | High (long context) | **7.0** | *Strong* — one flag, massive context window gains |
| **Model selection (right tool)**   | Very High     | **8.5**  | *Essential* — a well-chosen 7B beats a badly-offloaded 70B |
| **llama-bench tuning (-ngl)**      | Medium        | **6.5**  | *Worth It* — find your GPU's sweet spot, not max offload |
| **Speculative decoding**           | Low (speed only) | **6.5** | *Worth It* — free speed if good draft model exists; setup varies |
| **PagedAttention / vLLM**          | Medium        | **8.0**  | *Essential* — handles out-of-memory gracefully, near-zero adoption cost |
| **MoE models (pick them)**         | Very High per-token | **7.5** | *Strong* — you just choose a MoE model; the speed is free |
| **Knowledge distillation**         | Training only | **7.0**  | *Strong* — essential if building, not if just running existing models |
| **Router / ensemble**              | Medium        | **5.5**  | *Worth It* — good for production routing; overkill for single-user |
| **Offloading to CPU/RAM**          | Low (extends capacity) | **5.0** | *Worth It* — lets you run anything eventually, speeds tank |

---

## Part 2: The Free List 🆓

These require **zero engineering effort** — no code changes, no training, no new tools. Just configuration or model selection. Yet they deliver outsized results.

### Tier S: Truly Essential (WI 9-10)

#### 1. **Prompt Templates — WI: 10/10**
Using a proper instruction template vs. no template is the single biggest "free" quality improvement available.

```
BAD (raw):    "write me a python script to parse csv"
GOOD (template): "You are a helpful coding assistant. Write a Python script to parse CSV files..."
```

**Impact**: 20-40% better output quality on virtually every task.
**Cost**: Copy a template file. Done.
**Why people ignore it**: They think "the model should understand me" — but models are *trained* on templated data and expect to receive it.

#### 2. **Temperature: Use 0.3-0.7 for Chat, Not 0.0 — WI: 9.5/10**
Most people leave temperature at 0.0 out of habit ("I want consistent answers"). For creative, conversational, and even factual tasks, 0.3-0.7 produces more coherent and natural text.

| Task Type    | Best Temp | Why                          |
|--------------|-----------|------------------------------|
| Creative/chat | 0.5-0.8  | More varied, less robotic responses |
| Coding       | 0.2-0.4   | Still consistent but fewer hallucinations than 0.0 |
| Factual QA   | 0.1-0.3   | Low randomness but not brittle |
| Math/logic   | 0.0-0.1   | Yes, here zero is right       |

**Impact**: Surprisingly significant — models at temp 0.0 can get stuck in repetition loops or give drier, less useful answers.
**Cost**: Change one number.
**Key insight**: Temperature doesn't make the model "wrong" — it explores nearby tokens instead of always picking the most probable one. Most of the time, nearby tokens are equally valid and more human-like.

#### 3. **Pick Q8_0 Over Q4 for Chat Models — WI: 9/10**
This is the big one most people get backwards. For conversational/chat models (not coding or math), Q8_0 often *outperforms* Q4_K_M in actual usefulness despite using ~2× more VRAM.

| Format | VRAM (70B) | Chat Quality | Code Quality | Speed vs FP16 |
|--------|------------|--------------|--------------|---------------|
| Q4_K_M | ~38 GB     | Good         | Decent       | Fast          |
| Q8_0   | ~72 GB     | **Excellent** | **Good**     | Similar       |

**Why this matters**: A Q8 model that fits entirely in GPU RAM is often *faster* than a Q4 model that overflows to CPU because:
- GPU is 10-50× faster than CPU for inference
- No latency from swapping layers back and forth
- The "extra" VRAM cost pays for itself in speed

**WI = 9**: Essential if you have 80GB+. If you only have 24GB, this isn't applicable — stick to Q4 there.

#### 4. **FlashAttention / cuDNN Attention — WI: 8.5/10**
Modern backends (llama.cpp ≥0.3+, vLLM, Ollama) support FlashAttention natively. It often auto-enables on newer GPUs. But on some setups it doesn't activate.

**What it does**: Reduces memory bandwidth for attention by ~40% and speeds up processing by 20-50%.
**Cost**: Check your backend version, enable if available. One line in config or just works.

#### 5. **Pick the Right Model (Stop Chasing Parameters) — WI: 8.5/10**
The biggest free optimization is picking a model that actually fits your hardware well rather than forcing a huge model to work poorly.

```
BAD: Running a heavily quantized/offloaded 70B that generates at 2 tokens/sec
GOOD: Running a fine-tuned 7B that fits entirely in GPU at 45 tokens/sec
```

**Rule of thumb**: A well-fitting 8B model beats a badly-offloaded 70B for most tasks because:
- Speed difference = 15-30× faster
- Latency per token = instant vs painful pauses
- Quality for chat/writing is often comparable (or better, since it wasn't crushed by quantization)

**WI = 8.5**: This is essential but requires the mindset shift of "smaller can be better."

---

### Tier A: Strong Worth It (WI 7-8)

#### 6. **max_tokens / max_completion_tokens Tuning — WI: 8/10**
Default settings often allow 4096 or even 8192 tokens of output. Most user queries need <512.

| Setting    | Impact                                    |
|------------|-------------------------------------------|
| 4096 (default) | Model wastes compute on long responses you'll ignore |
| 1024       | Good for most tasks — cuts inference 3-4× when answers are short |
| 512        | Perfect for chat/Q&A; code might need more |

**Cost**: Change one config value. Set different limits per use case.
**Impact**: Up to 75% faster response times on simple queries.

#### 7. **Context Window Trimming / Summarizing — WI: 7.5/10**
For multi-turn conversations, old turns take up KV cache memory. Instead of keeping everything:

- Trim to last N messages (keep last 8-16 turns)
- Or summarize older turns into a short paragraph ("Earlier you asked about X and I answered...")

**Impact**: Can free 30-50% of KV cache for long conversations. Lets you keep more recent context without hitting limits.
**Cost**: Add a simple preprocessing step (or use a tool that does it automatically).

---

### Tier B: Worth It (WI 5-6)

#### 8. **llama-bench / llama-optimus Tuning — WI: 6.5/10**
Run `llama-bench` once to find your GPU's sweet spot for `-ngl` (GPU layers). Most people just set it to the max and get suboptimal results.

Example: Your RTX 4090 might prefer -ngl 37 over -ngl 40 because of how the last few layers spill to CPU in a way that hurts more than helps.

**Cost**: Run benchmark script once (10 min). Save config.
**Impact**: 10-20% speed improvement — compounding free money.

#### 9. **KV Cache Quantization (one flag) — WI: 7/10**
`--cache-type-k q8_0 --cache-type-v q8_0` in llama.cpp cuts KV cache memory by ~50% for long contexts.

**Impact**: Allows 2-4× longer conversations before hitting VRAM limits.
**Cost**: Add two flags to your launch command. Done.

---

## Part 3: Quick Reference Cheat Sheet

For someone who wants the biggest wins in order:

| # | What to Do                    | Effort    | Impact | WI   |
|---|-------------------------------|-----------|--------|------|
| 1 | Use proper prompt templates   | 5 min     | ⭐⭐⭐   | 10   |
| 2 | Set temp to 0.3-0.7 for chat  | 1 click   | ⭐⭐     | 9.5  |
| 3 | Pick Q8 if it fits in GPU     | 1 download| ⭐⭐⭐   | 9    |
| 4 | Ensure FlashAttention works   | Check version | ⭐⭐ | 8.5  |
| 5 | Choose right-sized model      | Research  | ⭐⭐⭐   | 8.5  |
| 6 | Cap max_tokens (512-1024)     | 1 config  | ⭐⭐    | 8    |
| 7 | Trim/summarize old context    | Script    | ⭐⭐    | 7.5  |
| 8 | Run llama-bench once          | 10 min    | ⭐      | 6.5  |
| 9 | Enable KV cache quantization  | 2 flags   | ⭐⭐    | 7    |
|10 | Use a MoE model               | Pick one  | ⭐⭐⭐   | 7.5  |

---

## Part 4: The "Free Optimization" Decision Framework

How to know if something is worth pursuing:

```
Is it free? (zero/near-zero effort)
    ├─ YES → Do it immediately, no debate
    └─ NO → Evaluate with WI Score
         ├─ 7+ → Plan to do it
         ├─ 5-6 → Worth it if you have time
         └─ <5 → Skip unless specific need
```

The key insight: **most people are doing 3 out of these 10 things wrong or not at all**, and fixing them costs nothing. It's like the difference between "knowing" to set temperature correctly and actually *doing* it.

---

*Created: 2025-01-XX | Framework V1 — dual-metric (VPM + WI Score)*
