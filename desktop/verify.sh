#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
d=dist/0.2.0
"$d/听记.app/Contents/MacOS/TingJi" --verify >vendor/mcheck.log 2>&1 & a=$!
docker exec -w /work/dist/0.2.0/TingJi-Linux-x64 tingji-test-desktop ./tingji --verify >vendor/lcheck.log 2>&1 & b=$!
docker exec -e LANG=C.UTF-8 -w /work/dist/0.2.0/TingJi-Windows-x64 tingji-wine-desktop xvfb-run -a /usr/lib/wine/wine64 TingJi.exe --verify >vendor/wcheck.log 2>&1 & c=$!
wait "$a"; echo MacPass; wait "$b"; echo LinuxPass; wait "$c";echo WinPass
