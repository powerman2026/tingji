#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
cargo build --locked --release
bash desktop/linux.sh --locked
bash desktop/win.sh --locked
cd desktop
npm run build
touch build.rs
cargo build --release --locked >../vendor/m2.log 2>&1 & a=$!
bash linux.sh --locked >../vendor/l2.log 2>&1 & b=$!
bash win.sh --locked >../vendor/w2.log 2>&1 & c=$!
wait "$a"; wait "$b"; wait "$c"
