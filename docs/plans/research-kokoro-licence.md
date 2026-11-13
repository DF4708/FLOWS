# Research: shipping Kokoro-82M on-device in closed-source FLOWS (2026-11-13)

Read-only research; sources were fetched 2026-11-13. This is not legal advice. Confidence: HIGH = read in the primary file; MEDIUM = one primary source plus inference; LOW = inference or secondary source.

## 1. Weights and voice packs
- The model card says the weights are Apache-2.0 ("This is an Apache-licensed model, and Kokoro has been deployed in numerous projects and commercial APIs"). HIGH.
  https://huggingface.co/hexgrad/Kokoro-82M (README and the hub licence tag).
- Training data per the card: "permissive/non-copyrighted audio data": public-domain audio, Apache/MIT-licensed audio, and synthetic audio from closed commercial TTS providers (no open-model or voice-clone audio). A few hundred hours in all. HIGH.
- Two CC BY sets are named (Koniwa under 1 h, CC BY 3.0; SIWIS under 11 h, CC BY 4.0). The card says nothing about a notice duty for the weights. Attribution in the app's acknowledgements screen is cheap insurance. MEDIUM.
- The card sets no non-commercial limit and no field-of-use limit. The only restriction is Apache-2.0 itself: keep the licence text and notices. The voice packs sit in the same repo under the same tag. HIGH.
- Risk: the "synthetic audio from closed commercial TTS providers" is the author's claim, not provable from outside. Those providers' terms are not our contract, but a future dispute is possible. LOW risk, MEDIUM confidence.
- Size: kokoro-v1_0.pth is 327 MB (fp32), per the hub file listing. HIGH.

## 2. Text-to-phoneme: misaki, espeak-ng, GPL
- The official `kokoro` Python package uses misaki for G2P. misaki's LICENSE is Apache-2.0. HIGH.
  https://github.com/hexgrad/misaki (LICENSE, README, misaki/en.py).
- misaki English path (en.py): look up the word in `us_gold.json` (3.0 MB), then `us_silver.json`; then suffix/number/acronym rules; all-caps unknown words are spelled letter by letter. Anything the lexicon returns None for goes to `self.fallback`. HIGH.
- Correction to the common belief: in the current main branch the DEFAULT fallback (`fallback=None`) is a small BART neural G2P loaded from the hub model `PeterReid/graphemes_to_phonemes_en_us` (hub tag: Apache-2.0). espeak-ng is only used if the caller passes `espeak.EspeakFallback(...)`. The README example and the `kokoro` README ("used for English OOD fallback and some non-English languages") still show espeak-ng, so Python users often have it installed. HIGH for the code, MEDIUM for which one older releases used.
- misaki's pyproject installs `phonemizer-fork`, `espeakng-loader`, `torch`, `transformers`, `spacy` for English. None of that is needed if we port only the lexicon logic. HIGH.
- espeak-ng licence: "GPL version 3 or later" (its README; COPYING is GPL-3.0 text). Its data (dictionaries, phoneme tables) are in the same repo under the same licence; I found no data exception. HIGH.
- GPL in an App Store app: the FSF said in 2010 that Apple's App Store terms (usage rules in section 9) add "further restrictions" the GPL forbids; it was about GNU Go, removed from the store.
  https://www.fsf.org/blogs/licensing/more-about-the-app-store-gpl-enforcement . HIGH that this is the FSF position.
- VLC case: VLC for iOS was removed in January 2011 after a VLC developer complained about GPL breach; it came back only after VideoLAN relicensed that code (LGPL/MPL-style). Press coverage only (techspot, cultofmac, engadget); I did not find a primary FSF or VideoLAN statement on the return. MEDIUM.
- Conclusion: do NOT link, bundle or embed espeak-ng code or its dictionary files in the app. Confidence HIGH that it is unsafe for a closed App Store binary.
- Build-time-only use: the FSF FAQ says a program's output is generally not covered by the program's licence, except where the output copies the program's own content (checked in https://www.gnu.org/licenses/gpl-faq.html; the page was truncated, so the "output" entry is MEDIUM). So pronunciations that espeak-ng produces for OUR word list are probably not GPL-bound. But a bulk dump that reproduces espeak-ng's own dictionary (its en_list exceptions) is a copy of GPL data. We cannot tell which entries come from rules and which from the dictionary list. Verdict: do not use; the doubt is not worth it. MEDIUM-LOW (no court ruling found).

## 3. Licence-safe English G2P options
| Option | Licence | Where from | Unknown words |
|---|---|---|---|
| misaki gold/silver lexicons (about 90k + 93k entries per the voice-g2p port) | Apache-2.0 (repo LICENSE; hub dataset tag) | hexgrad, hand-built; I could NOT find any statement of provenance (CMUdict? Wiktionary?) in the README, the data folder or the commit messages | Fallback below; capitalised words reuse the lowercase entry; unknown all-caps are spelled out |
| CMU Pronouncing Dictionary (cmusphinx/cmudict) | BSD-2-clause style: keep the notice and disclaimer in docs. HIGH | CMU Speech Group, 134k words | No built-in handling; needs a G2P model trained on it |
| `voice-g2p` 0.2.2 (Rust port of misaki English) | MIT, safe Rust deps only (fancy-regex, serde, serde_json, thiserror, unicode-normalization) per its Cargo.toml | https://github.com/rgbkrk/voicers | Calls the espeak-ng binary for unknown words and uses a spaCy subprocess: both must be removed (GPL; no subprocesses on iOS) |
| `any-tts` 0.2.0 Kokoro G2P (MIT OR Apache-2.0) | Its NOTICE says: voice-g2p lexicons (MIT), British lexicons from misaki (Apache-2.0), "removal of external espeak subprocesses", "bounded deterministic Rust fallback cache" | https://github.com/TM9657/any-tts | A Rust fallback exists; I did not read its source, so its method and its data licence are unverified (LOW) |
| PeterReid BART G2P (en_us, en_gb) | Apache-2.0 hub tag; training data not stated | https://huggingface.co/PeterReid/graphemes_to_phonemes_en_us | It is the OOV model misaki itself uses; needs a transformer runtime (or an export to Core ML) |
| Own letter-to-sound model trained on CMUdict (plus the misaki lexicon) | Ours; inputs BSD / Apache | We write it (a small seq2seq or decision-tree rules) | Best control; costs engineering time |
- Place and road names: no list is in any of these. Plan: (1) lexicon hit for common words (Street, Avenue, Highway, many city names); (2) a neural or rule-based letter-to-sound model for the rest; (3) optional curated override table for the 500 to 2,000 most-spoken local names, built by hand (pronunciation facts typed by us, no GPL source). Public-domain gazetteers (GNIS, Census) carry spellings, not pronunciations. MEDIUM.
- Neural G2P output differs from espeak-ng's, and Kokoro was trained with misaki-style phonemes, so quality on names is "usually understandable", not perfect. MEDIUM.

## 4. Kokoro runtimes without large or unsafe dependencies
- `any-tts` 0.2.0 (MIT OR Apache-2.0): a Candle-based Kokoro backend with in-tree Rust phonemizer, reads `model.safetensors` or `.pth`, "parity tuning is still ongoing". Its default features also enable qwen3-tts (Alibaba-origin model), omnivoice, vibevoice, voxtral and `download` (reqwest); a `kokoro` build must set `default-features = false`. Its `kokoro` feature adds lindera/IPADIC and pinyin for Japanese and Chinese (large data, not needed for English; drop them). HIGH for the manifest, LOW for the quality of the port.
- candle-core is not unsafe-free: a spot check of `candle-core/src/cpu_backend/mod.rs` finds 21 `unsafe` occurrences, and Candle uses memmap2 and BLAS/Accelerate FFI. It fails FLOWS's zero-unsafe rule. HIGH.
- `ort` is a binding to the C++ onnxruntime (FFI, unsafe, many MB binary). Fails the rule. NobodyWho (the closest app-level user) chose ONNX for its on-device Kokoro. HIGH for ort being FFI.
- Kokoros (lucasjinreal, Apache) uses ONNX and espeak-ng; excluded because of GPL and onnxruntime. VoiRS lists ONNX Runtime; excluded. MEDIUM.
- I found no Kokoro runtime in pure safe Rust. `tract` (pure-Rust ONNX engine) exists but I did not verify it runs Kokoro or is unsafe-free. UNKNOWN.
- Size options (onnx-community/Kokoro-82M-v1.0-ONNX file listing; the author's checkpoint is Apache-2.0 and the ONNX repo's licence tag was not re-checked):
  - fp32 model.onnx 325.5 MB (.pth 327.2 MB)
  - fp16 163.2 MB
  - int8 model_quantized.onnx 92.4 MB; uint8 177.5 MB (variants differ in which ops were quantized); q8f16 86.0 MB
  - q4 305.2 MB; q4f16 154.6 MB (oddly large; check)
  - uint8f16 114.2 MB
  Voice packs add about 0.5 MB each. HIGH for sizes, UNKNOWN for audio quality of the quantized models (must be listened to).
- Practical on-device route that keeps the Rust graph zero-unsafe: convert the model to Core ML (Apple's framework executes it; reached through a Swift facade, an OS-mediated boundary like the existing `flows-bridge`), and keep ONLY the G2P (lexicon, rules, numbers) in safe Rust. Not verified that Kokoro converts cleanly (its vocoder and length regulator are dynamic-shape heavy); this is the main engineering unknown. MEDIUM-LOW.

## Provider origin (no RU/CN/IR/NK)
- hexgrad is a pseudonymous GitHub user; the account's country is not shown. Kokoro is built on StyleTTS 2 (Columbia University, MIT licence, from memory: not re-read). I found no sign of Russian, Chinese, Iranian or North Korean operation. The same applies to misaki, voice-g2p (rgbkrk), any-tts (TM9657, Germany-based Flow-Like per its homepage), PeterReid. MEDIUM.
- Exclude: misaki's zh/ja/vi extras (jieba, pypinyin etc. are Chinese-community packages; not needed for English) and the any-tts `qwen3-tts` feature (Alibaba model code). Do not take the Chinese or Japanese data from any of these.

## 5. Bottom line
Recommended path (licence-safe, conditional):
1. Kokoro-82M weights plus the American-English voice packs (Apache-2.0), with a notices screen that carries the Apache text, plus the two CC BY credits.
2. G2P: our own safe-Rust port of misaki's English logic (lexicon lookup, suffix and number rules), with the Apache-2.0 gold/silver JSON lexicons, with NO espeak-ng, no spaCy, and none of the Python stack. Use `voice-g2p` (MIT) as a reference or starting point.
3. Unknown words (place and road names): a small G2P model or rule set that we train ourselves on CMUdict (BSD) plus the misaki lexicons, with a hand-made override table for the most-spoken local names. The PeterReid BART model (Apache-2.0) is an alternative only if it can be run without unsafe code.
4. Runtime: Core ML behind the Swift facade (not Candle or ort, which contain unsafe or C++), using the fp16 variant (about 163 MB) or the best-sounding quantized one.

Confidence: MEDIUM that the licence path is sound (weights, misaki code and lexicons, CMUdict, own model are all permissive). LOW-MEDIUM that the whole thing is deliverable (Core ML conversion and OOV name quality are unproven).

Main risks, in order:
1. Provenance of the misaki lexicons is undocumented; if they were copied from a source with a copyleft or non-commercial licence, the Apache label would not cure it. Mitigation: ask hexgrad in an issue; or rebuild the lexicon from CMUdict plus our own entries; or diff the lexicon against CMUdict and espeak-ng output to look for GPL-only content (only for checking, never shipped).
2. Core ML conversion of Kokoro and its audio quality at fp16 or int8 are unproven on device.
3. Name pronunciation quality without espeak-ng.
4. A GPL dictionary leaking in through a dependency (check `Cargo.lock` and `cargo about`); keep the any-tts and voice-g2p espeak and spaCy paths out.

## Source URLs
- https://huggingface.co/hexgrad/Kokoro-82M (and /raw/main/README.md)
- https://github.com/hexgrad/misaki (README.md, LICENSE, misaki/en.py, misaki/espeak.py, pyproject.toml)
- https://github.com/hexgrad/kokoro (README.md)
- https://huggingface.co/PeterReid/graphemes_to_phonemes_en_us
- https://github.com/espeak-ng/espeak-ng (README.md licence section, COPYING)
- https://www.gnu.org/licenses/gpl-faq.html
- https://www.fsf.org/blogs/licensing/more-about-the-app-store-gpl-enforcement
- https://www.techspot.com/news/41908-apple-removes-vlc-app-from-app-store-gpl-to-blame.html (VLC)
- https://github.com/cmusphinx/cmudict (LICENSE)
- https://github.com/rgbkrk/voicers (crates/voice-g2p)
- https://github.com/TM9657/any-tts and https://docs.rs/crate/any-tts/latest
- https://huggingface.co/onnx-community/Kokoro-82M-v1.0-ONNX (file sizes via the hub API)
- https://github.com/huggingface/candle (candle-core/src/cpu_backend/mod.rs)
