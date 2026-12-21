#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
d="dist/0.2.0"
app="$d/听记.app"
a="$app/Contents"
w="$d/TingJi-Windows-x64"
l="$d/TingJi-Linux-x64"
dirs=("$a/Resources")
if [[ ${1:-all} != mac ]]; then dirs+=("$w" "$l"); fi
mkdir -p "$a"/{MacOS,Frameworks,Resources}
for dir in "${dirs[@]}";do
 mkdir -p "$dir/Models"
 cp -c models/* "$dir/Models/"
 cp tests/发布计划讨论.wav "$dir/双人会议示例.wav"
 cp vendor/*sense*/LICENSE "$dir/SenseVoice-License.txt"
 cp vendor/*seg*/LICENSE "$dir/Pyannote-License.txt"
 sed 's/0.1.0/0.2.0/' mac/Notices.txt >"$dir/Notices.txt"
done
cp desktop/target/release/tingji "$a/MacOS/TingJi"
cp target/release/meeting-core "$a/MacOS"
cp vendor/sherpa*lib/lib/{libonnxruntime,libsherpa-onnx-c-api}.dylib "$a/Frameworks"
cp vendor/TingJi.icns "$a/Resources/"
sed 's/tingji.recorder/tingji.desktop/;s/0\.1\.0/0.2.0/;s/<string>1<\//<string>2<\//' mac/Info.plist >"$a/Info.plist"
for f in "$a"/Frameworks/*.dylib "$a/MacOS/meeting-core";do codesign -fs - "$f";done
codesign -fs - "$app";codesign --verify --deep --strict "$app"
if [[ ${1:-all} == mac ]]; then exit 0; fi
cp desktop/target/win/x86_64-pc-windows-msvc/release/tingji.exe "$w/TingJi.exe"
cp target/win/x86_64-pc-windows-msvc/release/meeting-core.exe vendor/cross/*-win-x64-*/lib/{onnxruntime*,sherpa-onnx-c-api}.dll "$w/"
cp desktop/target/linux/x86_64-unknown-linux-gnu/release/tingji target/linux/x86_64-unknown-linux-gnu/release/meeting-core vendor/cross/*-linux-x64-*/lib/{libonnxruntime,libsherpa-onnx-c-api}.so "$l/"
cp desktop/icons/icon.png "$l/tingji.png"
