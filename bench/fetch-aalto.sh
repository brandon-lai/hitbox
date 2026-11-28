#!/bin/bash
# Fetch the Aalto 136M Keystrokes dataset (Dhakal et al., CHI 2018) and extract a fixed sample of
# laptop + QWERTY participants for the benchmark.
#
# Licence: "free to use for non-commercial use in your own research or projects with attribution".
# Hitbox only *evaluates* on it. Nothing from it is trained on, tuned on, or redistributed, which is
# why this script downloads it instead of the repo carrying it.
set -euo pipefail
cd "$(dirname "$0")/.."
RAW=data/raw
OUT=data/aalto
EVERY="${AALTO_EVERY:-56}"   # keep participants whose id hash lands in 1 of every N buckets (~1,600 people)
mkdir -p "$RAW" "$OUT"
if [ ! -f "$RAW/Keystrokes.zip" ]; then
  curl -fL --progress-bar -o "$RAW/Keystrokes.zip" https://userinterfaces.aalto.fi/136Mkeystrokes/data/Keystrokes.zip
fi
unzip -o -q -j "$RAW/Keystrokes.zip" 'Keystrokes/files/metadata_participants.txt' 'Keystrokes/files/readme.txt' -d "$OUT"
awk -F'\t' -v every="$EVERY" 'NR > 1 && $10 == "laptop" && $6 == "qwerty" {
  h = ($1 * 2654435761) % 4294967296
  if (h % every == 0) print "Keystrokes/files/" $1 "_keystrokes.txt"
}' "$OUT/metadata_participants.txt" > "$OUT/sample.txt"
echo "Extracting $(wc -l < "$OUT/sample.txt" | tr -d ' ') participants"
xargs unzip -o -q -j "$RAW/Keystrokes.zip" -d "$OUT/files" < "$OUT/sample.txt" 2>/dev/null || true
ls "$OUT/files" | wc -l | xargs echo "Participant files:"
