#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
bash tests/sample.sh
mkdir -p vendor/Test.app/Contents
cp -cR dist/听记.app/Contents/ vendor/Test.app/Contents/
swiftc -DTEST_UI -target arm64-apple-macosx14.0 mac/*.swift tests/Acceptance.swift -o vendor/Test.app/Contents/MacOS/TingJi
codesign -fs - vendor/Test.app
vendor/Test.app/Contents/MacOS/TingJi "$PWD/tests/发布计划讨论.wav" "$PWD/vendor/notes.png"
