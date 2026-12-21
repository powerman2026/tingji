#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ ! -s models/asr.onnx || ! -s vendor/c-api.h ]];then bash prepare.sh;fi
bash tests/sample.sh
mkdir -p vendor/cross
cp desktop/cc-linux vendor/cross/cc-linux
chmod +x vendor/cross/cc-linux
for arch in linux-x64-shared win-x64-shared-MT-Release;do
 f="sherpa-onnx-v2.0.4-$arch-no-tts-lib"
 if [[ ! -s vendor/cross/$arch.tbz ]];then
 curl -fSL --retry 3 "https://github.com/k2-fsa/sherpa-onnx/releases/download/v2.0.4/$f.tar.bz2" -o "vendor/cross/$arch.tbz.part"
 mv "vendor/cross/$arch.tbz.part" "vendor/cross/$arch.tbz"
 fi
done
shasum -a 256 -c tests/cross.sha256
for f in vendor/cross/*.tbz;do tar xf "$f" -C vendor/cross;done
swift - < mac/icon.swift.txt
iconutil -c icns vendor/TingJi.iconset
(cd desktop; npm ci --no-audit --no-fund)
