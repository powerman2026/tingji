#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ ! -s models/asr.onnx || ! -s vendor/c-api.h ]]; then bash prepare.sh; fi
bash tests/sample.sh
swift - < mac/icon.swift.txt
iconutil -c icns vendor/TingJi.iconset
(cd desktop; npm ci --no-audit --no-fund; npm run build; cargo build --release --locked)
cargo build --release --locked
bash desktop/stage.sh mac
dist/0.2.0/听记.app/Contents/MacOS/TingJi --verify
