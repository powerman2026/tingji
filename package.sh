#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
app="dist/听记.app"
d="$app/Contents"
mkdir -p "$d"/{MacOS,Frameworks,Resources/Models}
cargo build --release --locked
cp target/release/meeting-core "$d/MacOS/"
cp vendor/sherpa*lib/lib/{libonnxruntime,libsherpa-onnx-c-api}.dylib "$d/Frameworks/"
cp models/* "$d/Resources/Models/"
cp vendor/*sense*/LICENSE "$d/Resources/SenseVoice-License.txt"
cp vendor/*seg*/LICENSE "$d/Resources/Pyannote-License.txt"
cp mac/Notices.txt "$d/Resources/"
cp mac/Info.plist "$d/"
swift - < mac/icon.swift.txt
iconutil -c icns vendor/TingJi.iconset
cp vendor/TingJi.icns "$d/Resources/"
swiftc -O -target arm64-apple-macosx14.0 mac/*.swift -o "$d/MacOS/TingJi"
for f in "$d"/Frameworks/*.dylib "$d/MacOS/meeting-core"; do codesign -fs - "$f"; done
codesign -fs - "$app"
codesign --verify --deep --strict "$app"
ditto -c -k --keepParent "$app" "dist/TingJi-0.1.0-arm64.zip"
