#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../dist/0.2.0"
export COPYFILE_DISABLE=1
hdiutil create -ov -fs HFS+ -format UDZO -volname "听记 0.2.0" -srcfolder "听记.app" TingJi-0.2.0-macOS-arm64.dmg >../../vendor/dmg.log 2>&1 & a=$!
python3 - <<'PY' &
import pathlib,zipfile
with zipfile.ZipFile("TingJi-0.2.0-Windows-x64.zip","w",compression=zipfile.ZIP_DEFLATED,compresslevel=5) as z:
 for f in pathlib.Path("TingJi-Windows-x64").rglob("*"):
  if f.is_file():z.write(f)
PY
b=$!
tar czf TingJi-0.2.0-Linux-x64.tar.gz TingJi-Linux-x64 & c=$!
docker exec -i -w /work/dist/0.2.0 tingji-test-desktop bash -se <<'DEB' &
p=$(mktemp -d)
mkdir -p "$p"/{DEBIAN,opt,usr/share/applications,usr/bin}
cp -R TingJi-Linux-x64 "$p/opt/tingji"
ln -s /opt/tingji/tingji "$p/usr/bin/tingji"
cat >"$p/DEBIAN/control" <<'EOF2'
Package: tingji
Version: 0.2.0
Architecture: amd64
Maintainer: TingJi <local@localhost>
Description: Local meeting transcription and configurable summaries
Depends: libc6 (>= 2.36), libwebkit2gtk-4.1-0, libgtk-3-0, libasound2, libdbus-1-3, libstdc++6, xdg-desktop-portal
Recommends: xdg-desktop-portal-gtk, libasound2-plugins, gnome-keyring, fonts-noto-cjk
EOF2
cat >"$p/usr/share/applications/tingji.desktop" <<'EOF2'
[Desktop Entry]
Type=Application
Name=TingJi
Name[zh_CN]=听记
Exec=/opt/tingji/tingji
Icon=/opt/tingji/tingji.png
Categories=AudioVideo;Office;
Terminal=false
EOF2
chmod -R go-w "$p"
dpkg-deb --root-owner-group -Zgzip -z3 --build "$p" TingJi-0.2.0-amd64.deb
DEB
d=$!
wait "$b";wait "$c";wait "$d";wait "$a"
shasum -a 256 TingJi-0.2.0-* >SHA256SUMS
