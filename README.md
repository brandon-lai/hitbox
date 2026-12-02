# Hitbox

**A Mac menu bar app that watches each keystroke, works out which key you meant from where the keys sit, how fast you pressed them and what you were writing, and quietly fixes the slip.** It's the physical-keyboard cousin of the iPhone's invisible hit-target resizing. A key press carries no touch point, so instead of resizing keys, Hitbox reinterprets them afterwards. Everything runs on your Mac.

- Site and live demo: https://hitboxmac.vercel.app · [Typing test](https://hitboxmac.vercel.app/test), once without Hitbox and once with it
- Download: [Hitbox 0.1.0](https://github.com/brandon-lai/hitbox/releases/tag/v0.1.0) (universal, macOS 14+). `main` is 0.1.1, not released yet: [what changed](#changes-since-010).
- Design: [DESIGN.md](DESIGN.md) · Benchmark: [bench/README.md](bench/README.md)

## What it does

| | |
| --- | --- |
| Fixes | The four slips a finger makes: a neighbour key (`morninf`), an extra key (`thhe`), a dropped key (`repot`), a swapped pair (`teh`). |
| Modes | **Watch only** (shadow mode, the default): changes nothing, counts what it would have fixed. **Fix at word end**: swaps in the word when you type a space or punctuation. **Fix as I type** (experimental): also swaps the safest single keys as you press them. |
| Trust rules | Neighbours only (the anchor rule). One backspace right after a fix restores what you typed and locks that word. Each undo raises the bar for that fix. Words you type three times, or restore twice, become yours. Anything macOS's spell checker accepts is left alone. Hands off while ⌘ ⌃ ⌥ are held, and after clicks or cursor moves until a new word starts. |
| Stays off | Password fields (Secure Input), terminals, code editors, remote desktops, password managers, games, layouts other than English QWERTY, input methods (Pinyin, Japanese, Korean), and any app you switch off. ⌃⌥⌘K pauses it anywhere. |
| Surfaces | Menu bar icon (watching, fixing, paused or off here, needs permission); today's count; the shadow-mode gate per preset; Settings for mode, how careful, apps, your words, your numbers and privacy; one onboarding screen; a faint underline under fixed words for the first week. |
| Privacy | No network code. No stored text. Counts, letter-pair slip counts and salted hashes in one SQLite file only you can read, with export and erase in Settings. |

## Results

Scored on real laptop typing from the [Aalto 136M Keystrokes](https://userinterfaces.aalto.fi/136Mkeystrokes/) dataset: 805 people and 74,966 words in the held-out test half.

| | Slips fixed | Wrong fixes / 1,000 words | Key held, p99 |
| --- | ---: | ---: | ---: |
| **Hitbox, careful (default)** | **20%** | **0.73** | 291 µs |
| Hitbox, balanced | 28% | 1.44 | 295 µs |
| Hitbox, eager | 32% | 2.01 | 291 µs |
| Hitbox, word end plus keystroke swaps | 23% | 2.07 | 321 µs |
| macOS autocorrect (`NSSpellChecker`) | 48% | 24.93 | – |

Measured against the PRD's gates:

- **Phase 1, latency under 2 ms at p99: passes.** p99 is 0.26–0.31 ms across modes and the worst key is 1.9 ms. Shadow mode holds no key at all, because it reads a copy after the key has gone through. The models take 77–92 MB resident.
- **Go/no-go, under 1 wrong fix per 1,000 words: passes** (0.73).
- **Go/no-go, at least 40% of slips caught: fails** on this public data (20%). So 0.1.0 ships the PRD's own fallback. It starts in shadow mode and shows each person whether *their* typing clears the gate. Word-end fixing is one click away, and keystroke mode is an opt-in experiment.

All variants, the method and its caveats are in [bench/README.md](bench/README.md).

## The PRD's open questions

1. **Does keystroke mode catch enough more than word-end mode to justify its risk?** No, not yet. It adds 2.8 points of slips fixed and nearly triples the wrong fixes (2.07 against 0.73 per 1,000 words). It ships as "Fix as I type (experimental)". Its swaps are re-judged at the word's end and undone if the whole word doesn't back them up.
2. **English only at launch?** Yes. The language models are built from English sentences and the key geometry is the MacBook US layout. Other English QWERTY layouts (British, Australian, Canadian, Irish, US International, ABC) share that geometry and are supported. With any other layout selected, Hitbox stays off rather than guess. That's the PRD's own "degrade" rule, taken one step safer.
3. **Sell a signed, auto-updating build too?** Not in 0.1.0. The PRD's caution about patents still applies (get a lawyer's view before charging), and there's a licence wrinkle: the three presets were chosen on half of a dataset licensed for non-commercial use, so a paid build would re-derive them from data it may use commercially, such as each person's own shadow-mode counts. 0.1.0 has no update check, so the privacy claim stays absolute. Sparkle can come with notarization.
4. **Product name?** Hitbox. The PRD's core insight is that "hit area on a physical keyboard becomes a probability", and a hitbox is exactly that: the region that counts as a hit. Short, lowercase-friendly, and free on GitHub.

## How it works

```
key press ─▶ event tap ─▶ engine ─▶ pass, swap, swallow, or rewrite the word ─▶ app
                              │
            keyboard channel model (neighbour Gaussians, extra, dropped and swapped keys, timing)
          + word model (43k words, Kneser–Ney bigrams) + character 7-gram (Witten–Bell)
          + "could it be something a distant key explains?" + Apple's spell checker as the last word
          + your words, your undos, your slip pattern
```

The decoder is a noisy channel. It scores `P(keys | word) · P(word)^λ` over every vocabulary word within two slips, found by walking a trie, and only fixes a word when the best candidate beats what you typed by a margin and holds most of the probability. A word only a distant key could explain counts against every fix, so `pood` is left alone (food? poor?) while `qiuck` is fixed. The [site](https://hitboxmac.vercel.app/how-it-works) explains it in plain words, and its demo runs the same decoder in the browser. `site/tests/parity.test.ts` proves the TypeScript port makes the same 4,704 decisions as the Swift engine.

### Your data on disk

One SQLite file, `~/Library/Application Support/Hitbox/hitbox.sqlite`, readable by you alone, with `secure_delete` on. The engine runs on the tap thread and never touches the disk. The main thread writes a word as soon as it becomes yours, and saves counts and the personal model every 30 seconds and at quit, only when they changed.

- **Upgrades keep your data.** `PRAGMA user_version` records the file's layout: 0.1.0 left it at 0, and 0.1.1 sets 1 with the same tables. `testOpensAStoreWrittenBy0_1_0` builds a file exactly as 0.1.0 wrote it and opens it. Saved state decodes field by field, so a field this version doesn't know is skipped and a missing one takes its default.
- **A save it can't read is never overwritten.** It's set aside under `personal.unreadable.<time>` and included in Export. If even that can't be written, the old save is left alone until a later launch can set it aside.
- **It stays small.** The learning tables have caps: 10,000 words typed but not yet made yours, and 5,000 undo records. Past a cap, they're cut back to the three quarters seen most often.
- **Erase everything leaves nothing behind.** It deletes every row, rebuilds the file and empties its write-ahead log, so no word lingers in free pages. `testErasingLeavesNoCopyInAnyFile` reads every byte of all three files to check.

### Repository

| Path | What |
| --- | --- |
| `engine/Sources/HitboxCore` | The engine as a Swift package: layout, channel, models, decoder, session engine (trust rules, undo, shadow accounting, learning), SQLite store, slip simulator. No AppKit, no network. |
| `engine/Sources/Hitbox` | The menu bar app. Event tap on its own high-priority thread, an injector that holds your next key until a rewrite has landed, permission handling that tears the tap down before anything else when access is revoked, the menu, Settings, onboarding, the underline flash, `--self-test` and `--render-ui`. |
| `engine/Sources/hitbox-cli` | `build` (models from Tatoeba), `bench` (the harness), `latency`, `try`, `export-web`. |
| `engine/Tests` | 42 XCTest cases: layout, channel, decoder, engine rules, shadow accounting, learning, and the store, including a file exactly as 0.1.0 wrote it. |
| `bench/` | `fetch-aalto.sh`, results as JSON and Markdown. |
| `site/` | Next.js 16 + shadcn/ui (Base UI) + Tailwind 4: home with the live demo, how it works, benchmark, privacy, download. `site/tests` covers the decoder's parity with Swift, the typing test, and the model loader. |

## Build and verify

```bash
bash engine/scripts/models.sh            # Tatoeba → words.bin, chars.bin; tunes on the synthetic set (~1 min)
bash bench/fetch-aalto.sh                # 1.5 GB download, extracts ~1,600 laptop QWERTY typists
cd engine
swift test                               # 42 tests; the timing test skips itself if other work starves it of CPU
.build/release/hitbox-cli bench aalto    # the table above (test split); --split dev for the other half
.build/release/hitbox-cli bench aalto --select   # re-chooses the presets on the dev split
.build/release/hitbox-cli latency        # the Phase 1 gate
HITBOX_SIGN_IDENTITY="Apple Development: …" bash scripts/build-app.sh   # dist/Hitbox.app and a zip
dist/Hitbox.app/Contents/MacOS/Hitbox --self-test   # real CGEvents through the tap logic into a text view
cd ../site && npm test && npm run build  # parity, typing test and loader tests, then the site
```

`--self-test` drives real `CGEvent`s through the same `TapProcessor` the live tap uses and into an `NSTextView` in a window it owns. It checks fixes, case, one-backspace undo and the lock, a key arriving mid-rewrite, modifiers, excluded apps, shadow mode, and the hold time. With Accessibility granted, it also runs the live system tap end to end.

## Decisions

- **Shadow mode is the default**, because the PRD makes shadow mode the gate and the public data doesn't clear it. Each person's menu bar shows their own gate, per preset, side by side.
- **Three presets, chosen on half the data.** The language models are trained on Tatoeba only. The thresholds were tuned on a synthetic slip set built from held-out Tatoeba sentences, then the three presets were picked on the Aalto dev half (135 settings) and scored once on the test half. The synthetic set's rate of distant-key slips was calibrated on the dev half too. All of this is recorded in [NOTICE](NOTICE).
- **Our own n-gram builder instead of KenLM.** It's the same model families (interpolated Kneser–Ney word bigrams, Witten–Bell character 7-grams), with no C++ dependency, built in about 25 s. Context keys are packed exactly into 64 bits, so there are no hash collisions.
- **Apple's spell checker as the last word.** It's consulted only when a fix is about to happen, in about 100 µs, and it knows inflections and your Learn Spelling words. It cut wrong fixes on rare but correct words.
- **One injection path for every app:** synthetic backspaces and retyped letters, with an ordering guard. The PRD's Accessibility-rewrite path for native apps is a follow-up.
- **No opt-in keystroke log.** The PRD suggests opt-in shadow logs for evaluation. 0.1.0 keeps counts only and evaluates on public and synthetic data instead, so "no stored text" holds without exceptions.

## Known limits

- **English QWERTY only.** With any other layout or an input method selected (Pinyin, Japanese including Romaji, Korean), Hitbox is off and its menu says so.
- **Panels that don't take focus**, like Spotlight's, count as the app behind them, so the per-app switch can't single them out.

## Changes since 0.1.0

On `main`, for 0.1.1 (not released yet):

- **A fix can't land where you clicked.** In the fixing modes, a click or caret move used to forget the word in progress a moment later, on another thread, so the next key could still finish the old word and send its fix to the new spot. Now it happens before the next key.
- **The rest of a word is not a word.** Switching mode in the middle of a word, or typing across midnight, could "fix" the word's tail on its own ("r" + "eport" became "rreport").
- **Typing never waits on the disk.** A word becoming yours used to be written on the key path.
- **Erase everything erases.** Deleted rows used to stay readable in the file's free pages and its write-ahead log.
- **A save this version can't read is kept**, set aside and included in Export, instead of being replaced with a fresh one.
- **The file stays small.** The learning tables have caps, and an idle Mac no longer rewrites the same rows every 30 seconds.
- **Input methods switch Hitbox off.** Pinyin, Japanese and Korean compose text over an English layout, and 0.1.0 took that layout for the input source itself.
- **Export says when it can't write the file** instead of failing silently.

## Not done, and blocked on you

- **Release 0.1.1.** The 0.1.0 download has none of the changes above. Build it with `scripts/build-app.sh` (and notarize, below), then publish a `v0.1.1` GitHub release with the zip named `Hitbox-0.1.1-universal.zip`, the name the site links to (`notarize.sh` calls its output `…-notarized.zip`). Then set `version` to `"0.1.1"` in `site/lib/site.ts`, add input methods to the download page's "v1 knows the MacBook US keyboard…" line, and push to `main` to deploy the site.
- **Notarization.** This Mac has Apple Development certificates only. Create a *Developer ID Application* certificate (Xcode → Settings → Accounts → Manage Certificates → +), store a notary profile with `xcrun notarytool store-credentials hitbox --apple-id … --team-id … --password <app-specific>`, then run `DEVELOPER_ID_APPLICATION="Developer ID Application: …" NOTARY_PROFILE=hitbox engine/scripts/notarize.sh`. Until then, the first launch needs System Settings → Privacy & Security → Open Anyway.
- **The live end-to-end tap check** needs you to allow `dist/Hitbox.app` in System Settings → Privacy & Security → Accessibility once. After that, `--self-test` runs it. Then, with Hitbox running, switch to Pinyin or Japanese once and check its menu says it's off.
- **Two weeks of your own typing in shadow mode**: the PRD's real go/no-go, and the "fewer backspaces and a speed gain" gate for keystroke mode (Settings → Your numbers tracks both).
- Not built (marked "not run" in the benchmark): the Core ML word re-ranker, a tiny character transformer, local LLM and Apple Foundation Models re-rankers, the Accessibility-rewrite path, Sparkle updates.

## Licence

Apache 2.0. See [LICENSE](LICENSE) and [NOTICE](NOTICE) for the Tatoeba and Aalto attributions.
