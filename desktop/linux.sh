#!/bin/bash
set -eu
root="$(cd "$(dirname "$0")/.." && pwd)"
sys="$root/vendor/cross/sys"
export PKG_CONFIG_ALLOW_CROSS=1 PKG_CONFIG_SYSROOT_DIR="$sys" PKG_CONFIG_LIBDIR="$sys/usr/lib/x86_64-linux-gnu/pkgconfig:$sys/usr/share/pkgconfig"
export CC_x86_64_unknown_linux_gnu="$root/vendor/cross/cc-linux"
export AR_x86_64_unknown_linux_gnu=/opt/homebrew/opt/llvm/bin/llvm-ar
export CARGO_TARGET_X86_64_UNKNOWN_LINUX_GNU_LINKER="$CC_x86_64_unknown_linux_gnu"
export CARGO_TARGET_DIR="$PWD/target/linux"
cargo build --release --target x86_64-unknown-linux-gnu "$@"
