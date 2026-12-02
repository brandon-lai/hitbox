---
name: Hitbox
description: The site for Hitbox, a Mac menu bar app that fixes typing slips from key geometry, timing and context.
colors:
  primary: "#0070a6"
  primary-hover: "#005b88"
  on-primary: "#fcfeff"
  background: "#f6fafd"
  surface: "#fcfeff"
  well: "#eff3f6"
  border: "#e3e7ea"
  input-border: "#7a8187"
  text: "#0d1217"
  text-muted: "#5e646a"
  link: "#005b88"
  mark: "#5acce9"
  mark-soft: "#b1e9f7"
  mark-wash: "#ecf7ff"
  mark-ink: "#00314c"
typography:
  body:
    fontFamily: Atkinson Hyperlegible Next
    fontSize: 17px
    fontWeight: 400
    lineHeight: 1.6
  display:
    fontFamily: Atkinson Hyperlegible Next
    fontSize: 72px
    fontWeight: 700
    lineHeight: 1.12
    letterSpacing: -0.02em
  heading:
    fontFamily: Atkinson Hyperlegible Next
    fontSize: 36px
    fontWeight: 700
    lineHeight: 1.12
    letterSpacing: -0.02em
  keys:
    fontFamily: Atkinson Hyperlegible Mono
    fontSize: 15px
    fontWeight: 400
    lineHeight: 1
rounded:
  control: 8px
  card-inner: 12px
  card: 20px
spacing:
  card-padding: 8px
  section: 96px
components:
  button-primary:
    backgroundColor: "{colors.primary}"
    textColor: "{colors.on-primary}"
    rounded: "{rounded.control}"
  button-primary-hover:
    backgroundColor: "{colors.primary-hover}"
    textColor: "{colors.on-primary}"
  keycap:
    backgroundColor: "{colors.surface}"
    textColor: "{colors.text-muted}"
  hit-area:
    backgroundColor: "{colors.mark}"
---

# Hitbox design

## Direction

**Scene.** Someone who types all day (support, writing, email, notes) at a laptop in an ordinary bright room, reading on a 13-inch screen. That decides light, calm and readable, not a dark "developer tool".

**World: the editor's non-photo blue pencil.** Copy editors marked proofs in a pale blue the printer's camera couldn't see, so corrections never showed up in print. Hitbox's fixes are meant to be just as invisible. Proofreader's marks map one to one onto the four slips the decoder knows: transpose (swapped pair), caret (dropped key), dele (extra key) and strike (neighbour key). The rut this category ships, a dark hero with a screenshot and a grid of feature cards, is what this replaces.

**Signature.** The live demo: the real decoder, ported to TypeScript and proven identical by a parity test, running in the page. Each key you press paints its hit area over itself and its neighbours in non-photo blue, so the product's central idea ("a hit area becomes a probability") is something you see, not read.

**Mirror test.** A neighbouring typing-tool PRD would land on dark mode, a neon accent, a keyboard photo and Inter. This lands on bond paper, pencil blue, proofreader's marks and a face built for telling letters apart.

## Colors

Two ramps and one pencil, generated with culori in OKLCH:

- **Paper** (hue 245, chroma 0.006–0.012): cool bond paper, never pure white. `paper-50` is the page, `paper-0` the card, `paper-100` the well.
- **Copy blue** (hue 240): the one thing you press. `copy-600` fills buttons; `copy-700` is the hover and the link colour.
- **Pencil** (`#5acce9`): hit areas, proofreader's marks and rules. Decoration only, never text: it measures 1.78:1 on paper. Where a mark is the only sign of something, as with the line under a word the typing test's Hitbox just fixed, `--mark-strong` (`copy-500`, 3.83:1 on a card) stands in.
- **Rouge** (`rouge-600`, `rouge-700`): only for letters typed wrong in the typing test (`--slip`, 6.50:1 on a card; `--slip-strong`, 8.57:1, for extra letters), always with an underline or a strike as well.

Rendered pairs, measured with `contrast.mjs` on every route at 1440 and 390 wide: 0 failures. The lowest is 5.36:1, for white on the primary button and for muted text on the well. Muted text on the page is 5.70:1, links 7.01:1, the focus ring 5.17:1. Input borders use `paper-500` (3.76:1) to clear the 3:1 boundary rule.

## Typography

Atkinson Hyperlegible Next for everything, and Atkinson Hyperlegible Mono for key legends and code. It was designed by the Braille Institute so similar characters can't be confused: the slashed zero and the distinct capital I and lowercase l are deliberate, for a product about telling keys apart. Weights are 400 and 700 only. Body is 17px at 1.6; display text is fluid up to 72px (`clamp(2.5rem, 7vw, 4.5rem)`), tracked −0.02em, balanced. Both faces ship as Latin subsets, so the symbols they don't carry (µ, →, ⌘ ⌃ ⌥, λ) fall back to `system-ui` and `ui-monospace`, never the browser's serif default. next/font has no metrics for these faces, so `app/layout.tsx` names the fallback stacks itself.

## Layout

A 72rem container with 20 or 32px gutters. Sections are separated by 96px. Text runs about 66 characters wide at most. The demo keyboard is one drawn object and scales as a whole to its container (container query units), so at 390px it is smaller, never reflowed. Each keyboard is sized to its key span (14.75 key widths for the full board, 10 for the phone's letter rows, 5 for the hit-area figure), so it sits centred in its well. Every page reflows down to 320px without sideways scrolling: link buttons wrap rather than widen their column, an arrow stays with the last word of its link, and the formula breaks only between its terms. A table wider than the screen scrolls inside a labelled region you can reach with Tab. Below 24rem the home numbers table tightens its cells. Below 27rem, which covers phones, the benchmark folds "Acts at" under each variant's name so every score fits beside it; only at 320px does the last column scroll.

## Elevation and shapes

Depth comes from a shadow ring (a 1px ring, a little lift, a little ambient) over `border: 1px solid transparent`, so forced-colours mode still draws an edge. Floating surfaces (the demo sheet, the download card) add a soft blue-tinted drop. Radii are concentric: 8px controls; a 20px outer sheet with 8px padding around a 12px inner panel. Keycaps take 16% of the key size.

## Motion

One staged entrance on the home hero: heading, lede and actions 100ms apart, each fading in with 4px of blur and a 12px rise over 300ms. Under reduced motion only the fade runs. Hit areas cross-fade their opacity over 300ms; buttons press to 0.96 over 150ms, never when disabled, and not under reduced motion. Hover styles live only under `(hover: hover)`, which Tailwind 4's `hover:` already does.

## Components

shadcn/ui on Base UI: Button, Toggle Group (the preset switch), Badge, Table, Kbd and Separator. The owned files changed from upstream are noted at their top: named transitions instead of `transition-all`, the 0.96 press, solid hover steps instead of `/80` fills, and focus outlines that are explicitly solid. In Tailwind 4, `outline-none` sets `outline-style: none`, which silently cancels `focus-visible:outline-2`.

## Known lint exceptions

- sloplint gate 20 ("no Hallmark stamp") is Hallmark's own bookkeeping and doesn't apply.
- The home page's menu-bar figure uses example numbers and says so in its caption.
