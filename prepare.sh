#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p vendor models
fetch(){
    if [[ ! -s "vendor/$1" ]]; then
        curl -fSL --retry 3 "$2" -o "vendor/$1.part"
        mv "vendor/$1.part" "vendor/$1"
    fi
}
root=https://github.com/k2-fsa/sherpa-onnx/releases/download
voice=3dspeaker_speech_eres2net_base_sv_zh-cn_3dspeaker_16k.onnx
asr=sherpa-onnx-sense-voice-zh-en-ja-ko-yue-2024-07-17
seg=sherpa-onnx-pyannote-segmentation-3-0
fetch c-api.h https://raw.githubusercontent.com/k2-fsa/sherpa-onnx/v2.0.4/sherpa-onnx/c-api/c-api.h
fetch sherpa.tbz "$root/v2.0.4/sherpa-onnx-v2.0.4-osx-arm64-shared-no-tts-lib.tar.bz2"
fetch "$asr.tar.bz2" "$root/asr-models/$asr.tar.bz2"
fetch "$seg.tar.bz2" "$root/speaker-segmentation-models/$seg.tar.bz2"
fetch "$voice" "$root/speaker-recongition-models/$voice"
shasum -a 256 -c tests/assets.sha256
for f in sherpa.tbz "$asr.tar.bz2" "$seg.tar.bz2"; do tar xf "vendor/$f" -C vendor; done
cp "vendor/$asr/model.int8.onnx" models/asr.onnx
cp "vendor/$asr/tokens.txt" models/
cp "vendor/$seg/model.onnx" models/seg.onnx
cp "vendor/$voice" models/voice.onnx
