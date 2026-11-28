#!/bin/bash
# Everything that can be checked without a person at the keyboard.
set -euo pipefail
cd "$(dirname "$0")/.."
swift test
bash scripts/build-app.sh
dist/Hitbox.app/Contents/MacOS/Hitbox --self-test --out dist/self-test.json --shot dist/self-test.png
.build/release/hitbox-cli latency --models Models 2>/dev/null || (swift build -c release --product hitbox-cli && .build/release/hitbox-cli latency --models Models)
