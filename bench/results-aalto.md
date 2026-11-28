### Aalto 136M Keystrokes (laptop, QWERTY sample, test split)

alignedSentences 9689 · participants 805 · sentences 12075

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

<details><summary>V1 wrong-fix examples</summary>

- slip thoe → the, meant those
- slip rason → jason, meant reason
- changed yall → y'all
- slip thest → these, meant tests
- slip treck → track, meant trek
- slip recoverd → recovery, meant recovered
- slip oher → her, meant other
- slip cheached → cheated, meant reached
- slip yeard → heard, meant years
- slip ecaliated → escalated, meant evaluated
- slip oayer → layer, meant player
- slip probabe → probate, meant probable
- slip sme → she, meant same
- slip waw → was, meant saw
- slip edo → ego, meant do

</details>

<details><summary>V2 wrong-fix examples</summary>

- slip hw → he, meant how
- slip waw → was, meant saw
- changed mimi → mini
- slip ax → as, meant fax
- slip jellu → jelly, meant kelly
- slip heffers → herders, meant jeffers
- slip modd → mode, meant mood
- slip sometone → sometime, meant someone
- slip stae → star, meant staged
- slip acific → acidic, meant pacific
- changed forks → forms
- changed chile → child
- slip hepo → help, meant heap
- slip exceot → except, meant expect
- slip facong → facing, meant faxing

</details>

<details><summary>V3 wrong-fix examples</summary>

- changed importannce → importance
- changed tim → tom
- slip exceot → except, meant expect
- slip moneyy → money, meant monday
- slip iss → is, meant has
- changed importannce → importance
- slip thsi → this, meant his
- slip extenaive → extensive, meant expensive
- slip reconize → recognize, meant recognizes
- slip thst → that, meant most
- slip bac → back, meant as
- changed dont → don't
- slip thr → the, meant try
- slip whould → should, meant would
- slip areaa → area, meant areas

</details>

<details><summary>V4 wrong-fix examples</summary>

- changed importannce → importance
- changed tim → tom
- slip exceot → except, meant expect
- slip moneyy → money, meant monday
- slip iss → is, meant has
- changed importannce → importance
- slip thsi → this, meant his
- slip extenaive → extensive, meant expensive
- slip reconize → recognize, meant recognizes
- slip thst → that, meant most
- slip bac → back, meant as
- changed dont → don't
- slip thr → the, meant try
- slip whould → should, meant would
- slip areaa → area, meant areas

</details>

<details><summary>V4+K wrong-fix examples</summary>

- slip hw → he, meant how
- slip waw → was, meant saw
- changed importannce → importance
- changed tim → tom
- slip jellu → jelly, meant kelly
- slip modd → mode, meant mood
- slip sometone → sometime, meant someone
- slip ggod → god, meant good
- slip exceot → except, meant expect
- slip facong → facing, meant faxing
- changed azerbajian → azerbaijan
- slip recorde → record, meant records
- slip moneyy → money, meant monday
- slip iss → is, meant has
- slip havd → have, meant had

</details>

<details><summary>V5 wrong-fix examples</summary>

- changed importannce → importance
- changed tim → tom
- slip exceot → except, meant expect
- slip moneyy → money, meant monday
- slip iss → is, meant has
- changed importannce → importance
- slip thsi → this, meant his
- slip extenaive → extensive, meant expensive
- slip reconize → recognize, meant recognizes
- slip thst → that, meant most
- slip bac → back, meant as
- changed dont → don't
- slip thr → the, meant try
- slip whould → should, meant would
- slip areaa → area, meant areas

</details>

<details><summary>V5+K wrong-fix examples</summary>

- slip hw → he, meant how
- slip waw → was, meant saw
- changed importannce → importance
- changed tim → tom
- slip jellu → jelly, meant kelly
- slip modd → mode, meant mood
- slip sometone → sometime, meant someone
- slip ggod → god, meant good
- slip exceot → except, meant expect
- slip facong → facing, meant faxing
- changed azerbajian → azerbaijan
- slip recorde → record, meant records
- slip moneyy → money, meant monday
- slip iss → is, meant has
- slip havd → have, meant had

</details>

<details><summary>V4·B wrong-fix examples</summary>

- changed importannce → importance
- slip repar → repair, meant repeat
- slip boutht → bought, meant brought
- slip ahad → ahead, meant had
- slip exceot → except, meant expect
- slip facong → facing, meant faxing
- slip tgen → ten, meant then
- slip moneyy → money, meant monday
- slip sto → stop, meant to
- slip isd → is, meant and
- changed importannce → importance
- slip ingo → into, meant info
- slip edvelopments → developments, meant development
- slip sy → say, meant may
- slip mosty → most, meant mostly

</details>

<details><summary>V4·E wrong-fix examples</summary>

- slip oayer → layer, meant player
- changed importannce → importance
- changed tim → tom
- slip ths → the, meant this
- slip forwared → forward, meant forwarded
- slip repar → repair, meant repeat
- slip boutht → bought, meant brought
- slip ahad → ahead, meant had
- slip exceot → except, meant expect
- slip facong → facing, meant faxing
- slip indu → hindu, meant indy
- slip tgen → ten, meant then
- slip moneyy → money, meant monday
- slip jugh → ugh, meant just
- slip iss → is, meant has

</details>
