### Synthetic slips on held-out Tatoeba sentences

sentences 8000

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

<details><summary>V1 wrong-fix examples</summary>

- slip aom → mom, meant tom
- slip tht → the, meant that
- slip fiehds → fields, meant friends
- slip daid → did, meant said
- slip ble → bye, meant able
- changed ziri → siri
- slip tmo → too, meant tom
- changed ziri → siri
- slip sens → send, meant sends
- slip hns → has, meant his

</details>

<details><summary>V2 wrong-fix examples</summary>

- slip terns → terms, meant turns
- slip hw → he, meant how
- changed vernal → verbal
- slip oud → our, meant out
- slip wauted → waited, meant wanted
- slip loles → loose, meant loves
- slip hij → him, meant his
- slip tg → th, meant to
- slip dz → da, meant do
- slip chilu → chili, meant child

</details>

<details><summary>V3 wrong-fix examples</summary>

- slip ttoo → too, meant to
- changed eveything → everything
- slip ehr → her, meant the
- slip yhus → thus, meant this
- slip thde → the, meant there
- slip bbug → bug, meant but
- slip dalled → called, meant dialled
- slip oliv → olive, meant olivia
- slip partnerf → partner, meant partners

</details>

<details><summary>V4 wrong-fix examples</summary>

- slip ttoo → too, meant to
- changed eveything → everything
- slip ehr → her, meant the
- slip yhus → thus, meant this
- slip thde → the, meant there
- slip bbug → bug, meant but
- slip qhatt → what, meant that
- slip dalled → called, meant dialled
- slip oliv → olive, meant olivia
- slip partnerf → partner, meant partners

</details>

<details><summary>V4+K wrong-fix examples</summary>

- slip hw → he, meant how
- slip smacl → smack, meant small
- slip stata → stats, meant stars
- slip oud → our, meant out
- slip ttoo → too, meant to
- changed eveything → everything
- slip chilu → chili, meant child
- slip tdat → teat, meant that
- slip tald → tale, meant talk
- slip settper → settler, meant settle

</details>

<details><summary>V5 wrong-fix examples</summary>

- slip ttoo → too, meant to
- changed eveything → everything
- slip ehr → her, meant the
- slip yhus → thus, meant this
- slip thde → the, meant there
- slip bbug → bug, meant but
- slip qhatt → what, meant that
- slip dalled → called, meant dialled
- slip oliv → olive, meant olivia
- slip partnerf → partner, meant partners

</details>

<details><summary>V5+K wrong-fix examples</summary>

- slip hw → he, meant how
- slip smacl → smack, meant small
- slip stata → stats, meant stars
- slip oud → our, meant out
- slip ttoo → too, meant to
- changed eveything → everything
- slip chilu → chili, meant child
- slip tdat → teat, meant that
- slip tald → tale, meant talk
- slip settper → settler, meant settle

</details>

<details><summary>V4·B wrong-fix examples</summary>

- slip ttoo → too, meant to
- changed eveything → everything
- slip ogf → of, meant off
- slip ehr → her, meant the
- slip canpt → cannot, meant can't
- slip yhus → thus, meant this
- slip thde → the, meant there
- slip devts → debts, meant seats
- slip bbug → bug, meant but
- slip qhatt → what, meant that

</details>

<details><summary>V4·E wrong-fix examples</summary>

- slip ttoo → too, meant to
- slip paes → pages, meant papers
- changed eveything → everything
- slip ogf → of, meant off
- slip ehr → her, meant the
- slip canpt → cannot, meant can't
- slip laec → lace, meant laws
- slip yhus → thus, meant this
- slip thde → the, meant there
- slip aent → went, meant sent

</details>
