#!/bin/bash
# Builds the language models from Tatoeba's English sentences (CC BY 2.0 FR) and tunes the presets on
# the synthetic held-out set. About a minute on Apple silicon.
set -euo pipefail
cd "$(dirname "$0")/../.."
mkdir -p data/raw engine/Models
if [ ! -f data/raw/eng_sentences.tsv ]; then
  curl -fL --progress-bar -o data/raw/eng_sentences.tsv.bz2 https://downloads.tatoeba.org/exports/per_language/eng/eng_sentences.tsv.bz2
  bunzip2 -kf data/raw/eng_sentences.tsv.bz2
fi
(cd engine && swift build -c release --product hitbox-cli)
engine/.build/release/hitbox-cli build
engine/.build/release/hitbox-cli bench synthetic --tune --limit 3000 --wrong-budget 0.4
