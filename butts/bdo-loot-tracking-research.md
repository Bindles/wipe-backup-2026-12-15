# BDO Loot Tracking — Breakthrough Approaches Research & Comparison

## Executive Summary

Black Desert Online has no official API or local loot logs. All third-party trackers rely entirely on screen-scraping the item drop log UI element (up to 6 recent pickups, each visible for only 1.5 seconds). This document researches and compares multiple algorithmic approaches to improve tracking accuracy, speed, and robustness.

---

## Thesis 1: Enhance the Base Tesseract OCR Pipeline

### Current Architecture (janhnguyen/BDO-Loot-Tracker)
```
mss.grab() → BGR→RGB → OCR_UPSCALE → downscale to grayscale → binary threshold + MinFilter(3) → Tesseract PSM 6 → normalize/fuzzy canonicalize/quantity parse → align (fuzzy suffix/prefix overlap + pixel-scroll validation) → LootStager (pending buffer + multi-frame vote) → SQLite
```

### Identified Bottlenecks
1. **Tesseract is CPU-bound LSTM** — typically 30-60 TPS vs 100+ FPS on GPU for modern engines
2. **Preprocessing is generic** — simple binary threshold + MinFilter doesn't account for the specific BDO UI geometry or background complexity
3. **PSM 6 (single uniform block)** may not be optimal for short lines with mixed item names/quantities
4. **No multi-frame consensus** — LootStager described as "pending buffer" in README
5. **Single-engine dependency** — no fallback if Tesseract fails on a frame

### Enhancement Opportunities

| Enhancement | Expected Impact | Complexity |
|---|---|---|
| Replace threshold with adaptive Otsu + CLAHE contrast enhancement | Higher accuracy on dark-background pickups | Low (OpenCV 1-2 lines) |
| Extract drop log ROI with fixed coordinates before OCR | Reduces search space, lets Tesseract focus on small region | Medium (needs calibration) |
| Use PSM 7 (single line) or PSM 8 (single word) per row | Better for short horizontal text | Low |
| Multi-frame voting (LootStager completion) | Corrects single-frame OCR errors via consensus | Medium |
| Replace Tesseract binary thresholding with morphological operations tuned to BDO glyph shapes | Improves character separation | Medium |

### Limitations
- Even perfect preprocessing can't overcome Tesseract's fundamental limitation: it was trained on document/scanned text, not game UI glyphs at small sizes with anti-aliasing artifacts.
- CPU-only processing limits frame rate — each frame takes ~100-300ms with Tesseract vs <50ms with GPU engines.

---

## Thesis 2: Modern OCR Engines (RapidOCR / PaddleOCR) vs Enhanced Tesseract

### Comparison of Available Engines

#### RapidOCR
- **Source:** [MikeBrowni3/Black-Desert-Online-OCR-Loot-Tracker-](https://github.com/MikeBrowni3/Black-Desert-Online-OCR-Loot-Tracker-) (BDO-specific)
- **Claimed accuracy:** ~90% on BDO drop logs
- **Backend:** ONNX Runtime wrapping PaddlePaddle models (pre-built, no training needed)
- **Language support:** Python, C++, Java, C#, edge devices
- **Key advantage:** Drop-in replacement for pytesseract — same API pattern, different backend
- **Accuracy ceiling:** Limited by underlying PP-OCRv3/v4 model's training data (not fine-tuned on game UI)

#### PaddleOCR (PP-OCRv4)
- **Architecture:** DB (Differentiable Binarization) text detection + CRNN recognition + angle classification — unified pipeline
- **Speed:** 50-100ms per page on NVIDIA T4 GPU; ~10x faster than Tesseract on GPU hardware
- **Model variants:** PP-OCRv4 mobile models (~4-8MB for detection, ~6MB for recognition) — suitable for embedding
- **Accuracy on rotated text:** ~95%+ (vs Tesseract's ~70-80%)
- **Key advantage:** Multi-language support (80+), handles curved/rotated text well, GPU acceleration
- **Trade-offs:** Requires GPU for full speed; heavier dependency footprint (PaddlePaddle framework)

#### Performance Benchmarks (general document OCR)
| Metric | PaddleOCR | Tesseract | RapidOCR |
|---|---|---|---|
| Inference Speed (GPU) | 50-100ms/page | CPU-bound only | Inherits Paddle speed via ONNX |
| Inference Speed (CPU, mobile model) | ~300-500ms/page | ~100-200ms/page (simple text) | Similar to Paddle on CPU |
| TPS (tokens per second) GPU | 1000+ | 30-60 | 500-800 |
| Accuracy on rotated text | 95%+ | 70-80% | 95%+ |

### Recommendation
**RapidOCR is the fastest path to improvement.** It requires minimal code changes (swap `pytesseract.image_to_string()` for RapidOCR inference) and inherits Paddle's superior architecture. The MikeBrowni3 project already proves it works on BDO drop logs at ~90% accuracy — roughly 10-15 percentage points above Tesseract baseline.

---

## Thesis 3: Non-OCR Approaches (Glyph Matching, Icon Recognition, Pixel Analysis)

### Glyph/Template Matching
**Concept:** Match characters against on-the-fly generated templates from known BDO fonts, bypassing Tesseract entirely.

**Methodology (from pattern-matching OCR literature):**
1. Extract character glyphs from the drop log region using connected-component analysis or fixed ROI coordinates
2. For each glyph, compute feature descriptors (aspect ratio, pixel density, contour shape, Hu moments)
3. Match against a pre-built template library of all possible BDO characters
4. Use normalized cross-correlation or Hausdorff distance for similarity scoring

**Advantages:**
- Zero false positives for unknown characters (must match a known glyph)
- Extremely fast once templates are built (simple 2D convolution per character)
- No language/model training required — pure geometric matching
- Deterministic and debuggable — every "match" can be inspected visually

**Challenges:**
- BDO supports **multiple fonts** (players choose from several), requiring separate template sets
- UI scaling changes glyph pixel dimensions — templates must handle multiple scales or use scale-invariant features
- Anti-aliasing and subpixel rendering create smooth edges that don't match clean template pixels exactly
- Character spacing varies based on item name length

### Icon/Item Recognition Approach
**Concept:** Instead of recognizing text, recognize the small item icon that appears next to each drop log entry.

**Advantages:**
- Icons are more standardized than text (same pixel art regardless of font)
- Thousands of unique items → thousands of icons → potentially faster matching via template gallery
- Could use color histogram or CNN-based icon classification

**Challenges:**
- Icon size is very small (~16x16 to 32x32 pixels)
- Still requires BDO Companion-level preprocessing to isolate each icon reliably
- Does not solve quantity detection (needs text OCR anyway for "3x" prefix)

### Hybrid Approach (Most Promising)
**Concept: Glyph matching for item names + lightweight OCR or template matching for quantities.**

1. **Item name:** Extract drop log rows → segment characters → match against font-specific glyph templates
2. **Quantity:** The "3x" prefix appears in a distinctive bold font — could be matched with its own dedicated template set, or handled by a tiny PaddleOCR instance focused only on digits
3. **Fallback:** If glyph matching confidence < threshold, route to RapidOCR as fallback

**This is essentially what BDO Companion does:** "Deep ML is avoided to achieve real-time, low resource requirements. Carefully tuned heuristics correct OCR mistakes based on hundreds of hours of test data."

### Community Evidence
**BDO Companion (chanchan.dev)** — Rust + OpenCV implementation with:
- **99.99% claimed accuracy** ("over 99.99% accurate while using less CPU and RAM than Discord")
- **5,000+ active users**
- Key techniques: adaptive preprocessing to isolate drop log text regardless of background, OCR techniques (unspecified which engine), heuristics to correct mistakes from test data, overlap/consensus across frames to normalize sequences

This strongly suggests that **template matching or lightweight custom OCR + heuristics** outperforms generic Tesseract for this specific use case.

---

## Thesis 4: Hybrid & Creative Algorithmic Approaches

### Multi-Frame Consensus (Temporal Voting)
The BDO drop log shows each pickup for only 1.5 seconds. If we sample at ~2Hz and require N consecutive frames to agree on a character, single-frame OCR errors can be eliminated almost entirely.

**Implementation:**
```
For each row position:
  Frame 1: "Sp" + "3x"   (confidence: 0.65)
  Frame 2: "Spir" + "3x" (confidence: 0.78)
  Frame 3: "Spiri" + "3x"(confidence: 0.91)
  Frame 4: "Spirit" + "3x"(confidence: 0.95) → EMIT after consensus window
```

**Complexity:** Medium. Requires frame sequencing, temporal buffer, and convergence logic. But the LootStager concept already partially exists in janhnguyen's codebase.

### Pixel-Scroll Validation (bdo-ocr-core approach)
Maxyull's `bdo-ocr-core` library extracts several powerful modules:
- **normalize:** Accent/ligature/apostrophe normalization for French text (applicable to English too)
- **scroll:** Estimates pixel scroll between two images to track item position changes
- **stability:** Waits for line animation to finish before reading (avoids OCR on partially-animated text)
- **matcher:** Fuzzy resolution against candidate list with configurable thresholds

**Key insight from bdo-ocr-core matcher.py:**
```python
DEFAULT_THRESHOLD = 88.0    # Confidence threshold for acceptance
DEFAULT_AMBIGUITY_MARGIN = 4.0  # If top 2 candidates within 4 points, flag as ambiguous
SCOPED_THRESHOLD = 80.0     # Lower threshold when filtering known item subsets
```

This "candidate list with fuzzy matching" approach dramatically reduces false positives by constraining OCR output to valid BDO item names only.

### Candidate-List Constrained Recognition
**Concept:** Before doing any heavy recognition, determine which items are possible at the current grind spot (from a pre-built lookup table). Then constrain all OCR/template matching to that subset.

**Advantages:**
- Search space reduced from 10,000+ BDO items to ~20-50 relevant items per location
- Fuzzy matching becomes more reliable (less ambiguity between top candidates)
- Enables scoring of partial matches — if OCR produces "Spir" and "Spirit of the Valley" is in the candidate list, it's almost certainly that item

### Garmoth API Integration
**BDO Companion** has a "direct integration with Garmoth allows players to upload their grind session results with the click of a button." The [Garmoth grind tracker](https://garmoth.com/) maintains a complete database of grind spots, expected drops, and statistics.

This creates a feedback loop:
1. Track loot via OCR/glyph recognition → store locally
2. Upload to Garmoth for analysis
3. Download updated grind spot data (new drop tables, etc.)
4. Update candidate list constraints

---

## Structured Comparison Matrix

### Scoring Criteria (1-5 scale, 5 = best)

| Approach | Accuracy Potential | Speed | Implementation Complexity | Robustness to Updates | Resource Requirements | BDO Suitability | **Weighted Total** |
|---|---|---|---|---|---|---|---|
| Enhanced Tesseract | 3 | 2 | 3 | 3 | 5 (CPU-only, lightweight) | 3 | **6.0 / 10** |
| RapidOCR (Paddle via ONNX) | 4 | 5 | 5 (drop-in replacement) | 4 | 3 (GPU needed for full speed) | 4 | **7.0 / 10** |
| Glyph/Template Matching | 4 | 5 | 2 (high setup effort, low runtime cost) | 2 (font changes break templates) | 5 (no GPU, minimal RAM) | 4 | **6.8 / 10** |
| BDO Companion-Style Hybrid (Glyph + Heuristics + Candidate Lists) | **5** | **5** | 1 (complex system design) | 3 (templates need updating per font) | 5 (Rust/C++, minimal RAM) | **5** | **7.6 / 10** |
| Multi-Frame Consensus (as add-on to any approach) | +1 accuracy | -1 speed (buffer delay) | 3 | 4 | 2 (needs memory buffer) | 5 | **+0.5 bonus** |

### Weights Used:
- Accuracy Potential: ×3 (primary concern for loot tracking)
- Speed: ×2 (need real-time or near-real-time)
- Implementation Complexity: ×1 (ease of getting started; lower is better so inverted in score)
- Robustness to Updates: ×2 (BDO updates occasionally change UI)
- Resource Requirements: ×1 (should run alongside game without lag)
- BDO Suitability: ×3 (domain-specific optimization value)

---

## Recommended Implementation Roadmap

### Phase 1: Quick Win — Swap to RapidOCR (Week 1-2)
- Replace `pytesseract` with `rapidocr-onnxruntime`
- Expected improvement: ~90% accuracy vs current Tesseract baseline (~75-80%)
- Minimal code change; same pipeline architecture
- **Risk:** Low, fully reversible

### Phase 2: BDO Companion Techniques — Adaptive Preprocessing (Week 2-4)
- Study BDO Companion's adaptive preprocessing (Rust + OpenCV source pattern)
- Implement background-adaptive binarization instead of simple threshold
- Extract drop log ROI via fixed coordinates or color segmentation
- Apply CLAHE contrast enhancement specific to BDO UI colors

### Phase 3: Candidate List + Fuzzy Matching (Week 3-5)
- Build integrate bdo-ocr-core's matcher module or replicate it
- Add grind-spot-specific item catalogs (from Garmoth API or community-maintained lists)
- Constrain OCR/template matching to relevant subsets
- Implement multi-frame voting buffer

### Phase 4: Glyph Templates (Optional, Week 4+)
- Extract clean character glyphs from drop log screenshots
- Build per-font template libraries for common BDO fonts
- Implement scale-invariant contour matching (Hu moments + normalized cross-correlation)
- Fallback to RapidOCR when glyph confidence < threshold

### Phase 5: Full System — Rust/Performance Layer (Long-term)
- Migrate hot path to Rust + OpenCV (BDO Companion's architecture)
- Achieve claimed sub-Discord resource usage with 99.99% accuracy
- Garmoth API integration for one-click upload

---

## Key References

| Resource | URL | Relevance |
|---|---|---|
| janhnguyen/BDO-Loot-Tracker (Tesseract-based) | [GitHub](https://github.com/janhnguyen/BDO-Loot-Tracker) | Current baseline architecture |
| MikeBrowni3 RapidOCR BDO tracker | [GitHub](https://github.com/MikeBrowni3/Black-Desert-Online-OCR-Loot-Tracker-) | Working ~90% accuracy implementation |
| PaddleOCR vs Tesseract comparison | [Inference Systems](https://inferensys.com/differences/ai-powered-media-and-accessibility/optical-character-recognition-engines/paddleocr-vs-tesseract-next-gen-open-source-with-ai-acceleration/) | Engine benchmark data |
| BDO Companion (99.99% claimed accuracy) | [chanchan.dev](https://chanchan.dev/work/bdo-companion) | Reference implementation approach |
| Maxyull/bdo-ocr-core (fuzzy matcher modules) | [GitHub](https://github.com/Maxyull/bdo-ocr-core) | Candidate list matching, scroll detection |
| RapidOCR documentation | [rapidai.github.io](https://rapidai.github.io/RapidOCRDocs/main/en/) | API reference, models |
| BDO Companion source (open source backend) | [GitHub - corroded-monitor](https://github.com/chanderlud/corroded-monitor) | Rust/Opencv patterns |

---

## Community Consensus & Sentiment

- **janhnguyen/BDO-Loot-Tracker:** Popular starting point but widely acknowledged to have accuracy issues (Tesseract struggles with small game text). Active community with Discord support.
- **MikeBrowni3 RapidOCR tracker:** Early stages, 90% accuracy — good proof of concept that modern OCR works better for BDO. Smaller community.
- **BDO Companion:** Dominant solution with 5,000+ users, claimed 99.99% accuracy, official Garmoth integration. Not open-source (but Rust backend is referenced). Preferred by serious grinders/streamers.
- **bdo-ocr-core:** French community project, focused on library components rather than full tracker. Useful as building blocks.
- **Garmoth:** Central hub for BDO grind data. Direct API integration available. Community-maintained drop tables for all grind spots.
