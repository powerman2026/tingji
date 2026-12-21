#!/bin/bash
# Generate a private test fixture locally. Never stage recordings in Git.
set -euo pipefail
cd "$(dirname "$0")/.."
out=tests/发布计划讨论.wav
[[ -s "$out" ]] && exit 0
tmp=$(mktemp -d)
say -v "${TINGJI_VOICE_A:-Tingting}" -o "$tmp/a.aiff" '大家好，今天我们来讨论产品发布计划。我们决定下周五发布新版本。请小王负责测试，周三提交报告。'
say -v "${TINGJI_VOICE_B:-Eddy (中文（中国大陆）)}" -o "$tmp/b.aiff" '好的，我会在星期三之前完成测试。我们还要准备一份客户说明文档，请小李来负责。'
ffmpeg -loglevel error -i "$tmp/a.aiff" -i "$tmp/b.aiff" -filter_complex '[0:a]apad=pad_dur=1[a];[1:a]apad=pad_dur=1[b];[a][b]concat=n=2:v=0:a=1[out]' -map '[out]' -ar 16000 -ac 1 "$tmp/demo.wav"
mv "$tmp/demo.wav" "$out"
