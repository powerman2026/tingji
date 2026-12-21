#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
create_container(){
 local name="$1" tag="$2"
 shift 2
 if ! docker container inspect "$name" >/dev/null 2>&1;then
 docker run -d --platform linux/amd64 --name "$name" -v "$PWD:/work" "debian:$tag-slim" sleep infinity
 else
 test "$(docker inspect -f '{{range .Mounts}}{{if eq .Destination "/work"}}{{.Source}}{{end}}{{end}}' "$name")" = "$PWD"
 docker start "$name"
 fi
 docker exec "$name" apt-get update
 docker exec -e DEBIAN_FRONTEND=noninteractive "$name" apt-get install -y --no-install-recommends "$@"
}
create_container tingji-test-desktop bookworm libwebkit2gtk-4.1-dev libasound2-dev libssl-dev libdbus-1-dev gcc g++ xvfb xauth fonts-wqy-zenhei dbus-x11 pulseaudio pulseaudio-utils libasound2-plugins xdg-desktop-portal-gtk xdg-desktop-portal xdotool imagemagick
create_container tingji-wine-desktop trixie wine64 xvfb xauth
bash desktop/sysroot.sh
