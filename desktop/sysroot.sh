#!/bin/bash
set -eo pipefail
mkdir -p vendor/cross/sys
docker exec tingji-test-desktop sh -c 'cd /; tar cf - usr/include usr/lib/gcc usr/share/pkgconfig usr/lib/x86_64-linux-gnu/pkgconfig usr/lib/x86_64-linux-gnu/*.so* usr/lib/x86_64-linux-gnu/*.a usr/lib/x86_64-linux-gnu/*.o usr/lib/x86_64-linux-gnu/glib-2.0 usr/lib/x86_64-linux-gnu/dbus-1.0' |tar xf - -C vendor/cross/sys
cd vendor/cross/sys
ln -sfn usr/lib lib
mkdir -p lib64
ln -sfn ../usr/lib/x86_64-linux-gnu/ld-linux-x86-64.so.2 lib64/ld-linux-x86-64.so.2
python3 - <<'PY'
import os,glob
for f in glob.glob('usr/lib/x86_64-linux-gnu/*'):
 if os.path.islink(f) and os.readlink(f).startswith('/'):
  t=os.readlink(f)
  os.unlink(f)
  os.symlink(os.path.relpath(t[1:],os.path.dirname(f)),f)
PY
