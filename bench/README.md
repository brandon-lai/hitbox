# Benchmark

One harness scores every approach the same way. Regenerate: `engine/.build/release/hitbox-cli bench aalto --split test --json bench/results.json --markdown bench/results-aalto.md` (after `bash bench/fetch-aalto.sh`) and `… bench synthetic --limit 8000`.

## Method

- **Real typing.** The [Aalto 136M Keystrokes](https://userinterfaces.aalto.fi/136Mkeystrokes/) dataset, laptop + QWERTY participants, a fixed hash-chosen sample of 1,588 people. They saw their text and corrected it, so each sentence is replayed as the fingers first produced it: every run of erased keys is put back in place of what was retyped (±1 key, for a dropped or extra letter). Sentences whose word count changed (a slipped space) are skipped.
- **Split.** Participants are split in two by id hash. *dev* chose the presets and calibrated the simulator; *test* is only scored. The numbers below are the test half.
- **Metrics.** A slip is a typed word within two edits of the word the participant was shown. *Slips fixed* is the share turned into that word. A wrong fix is any change that isn't that word, including turning a slip into the wrong word. Some are really right: the source sentences contain their own typos.
- **Synthetic.** Slips generated on 2% of Tatoeba sentences the models never saw, at rates with substitutions most common and 0.4% of keys landing on a non-neighbour (calibrated on the dev half).

## Aalto test split

| ID | Variant | Mode | Slips fixed | Slip keys fixed | Wrong fixes / 1,000 words | Missed | p99 latency | Words |
| --- | --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| V0 | No correction | None | 0.0% | 0.0% | 0.00 | 9768 | – | 74966 |
| V1 | macOS autocorrect (NSSpellChecker) | Word end | 47.6% | 50.8% | 24.93 | 3481 | – | 74717 |
| V2 | Key geometry + character n-gram | Keystroke | 8.9% | 8.2% | 2.47 | 8765 | 68 µs | 74966 |
| V3 | V2 + word model | Word end | 20.3% | 20.8% | 0.73 | 7754 | 313 µs | 74966 |
| V4 | V3 + timing | Word end | 20.4% | 20.9% | 0.73 | 7746 | 291 µs | 74966 |
| V4+K | V4 + keystroke swaps | Both | 23.2% | 23.4% | 2.07 | 7392 | 321 µs | 74966 |
| V5 | V4 + personal learning | Word end | 20.4% | 20.9% | 0.73 | 7746 | 288 µs | 74966 |
| V5+K | V5 + keystroke swaps | Both | 23.2% | 23.4% | 2.07 | 7392 | 311 µs | 74966 |
| V4·B | V4, balanced preset | Word end | 27.9% | 28.9% | 1.44 | 6959 | 295 µs | 74966 |
| V4·E | V4, eager preset | Word end | 32.1% | 33.0% | 2.01 | 6515 | 291 µs | 74966 |
| V6 | Tiny character transformer instead of the n-gram | – | not run | | | | | Needs a trained Core ML model; the harness takes one through the same Engine interface. |
| V7 | Local LLM re-ranker (Qwen 0.8B/2B via llama.cpp) | – | not run | | | | | Needs llama.cpp and gigabytes of weights; word-end only, outside the hot path. |
| V8 | Apple Foundation Models re-ranker | – | not run | | | | | The API exposes no token probabilities to re-rank with (PRD open point); not scored. |
| V9 | V5 hot path + LLM on unsure words | – | not run | | | | | Depends on V7 or V8. |

Resident memory with both models loaded: 77 MB.

Shadow-mode check (V4 settings, raw logs with backspaces): the app's own estimate is 4.4% of slips caught, 0.99 confirmed wrong fixes per 1,000 words and 6.83 more it can't confirm (non-words the typist kept), over 86810 words. The reconstructed ground truth says 20.4% and 0.73.

## Synthetic held-out set

| ID | Variant | Mode | Slips fixed | Slip keys fixed | Wrong fixes / 1,000 words | Missed | p99 latency | Words |
| --- | --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| V0 | No correction | None | 0.0% | 0.0% | 0.00 | 6403 | – | 61525 |
| V1 | macOS autocorrect (NSSpellChecker) | Word end | 63.5% | 63.6% | 16.58 | 1567 | – | 61459 |
| V2 | Key geometry + character n-gram | Keystroke | 19.7% | 17.8% | 1.11 | 5083 | 55 µs | 61525 |
| V3 | V2 + word model | Word end | 41.0% | 40.8% | 0.15 | 3772 | 308 µs | 61525 |
| V4 | V3 + timing | Word end | 43.5% | 43.9% | 0.16 | 3611 | 256 µs | 61525 |
| V4+K | V4 + keystroke swaps | Both | 48.2% | 48.0% | 1.06 | 3254 | 288 µs | 61525 |
| V5 | V4 + personal learning | Word end | 43.5% | 43.9% | 0.16 | 3611 | 251 µs | 61525 |
| V5+K | V5 + keystroke swaps | Both | 48.2% | 48.0% | 1.06 | 3254 | 272 µs | 61525 |
| V4·B | V4, balanced preset | Word end | 51.8% | 52.2% | 0.29 | 3071 | 258 µs | 61525 |
| V4·E | V4, eager preset | Word end | 55.7% | 56.1% | 0.42 | 2810 | 255 µs | 61525 |
| V6 | Tiny character transformer instead of the n-gram | – | not run | | | | | Needs a trained Core ML model; the harness takes one through the same Engine interface. |
| V7 | Local LLM re-ranker (Qwen 0.8B/2B via llama.cpp) | – | not run | | | | | Needs llama.cpp and gigabytes of weights; word-end only, outside the hot path. |
| V8 | Apple Foundation Models re-ranker | – | not run | | | | | The API exposes no token probabilities to re-rank with (PRD open point); not scored. |
| V9 | V5 hot path + LLM on unsure words | – | not run | | | | | Depends on V7 or V8. |

Resident memory with both models loaded: 77 MB.

## Latency

```
shadow: 81997 keys · p50 0.2 µs · p99 310.9 µs · max 1931 µs · word ends p99 585.4 µs
wordEnd: 81997 keys · p50 0.2 µs · p99 261.3 µs · max 945 µs · word ends p99 405.2 µs
keystroke: 81997 keys · p50 0.5 µs · p99 309.0 µs · max 1639 µs · word ends p99 752.7 µs
Models loaded in 0.04 s · resident 92 MB
```
