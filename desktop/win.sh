#!/bin/bash
set -e
export XWIN_SDK_VERSION=10.0.22621
export PATH="/opt/homebrew/opt/llvm/bin:$PATH"
export CARGO_TARGET_DIR="$PWD/target/win"
cargo xwin build --release --target x86_64-pc-windows-msvc "$@"
