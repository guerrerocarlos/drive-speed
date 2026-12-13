#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source Scripts/version.sh
arch="$(dpkg --print-architecture)"
root="$(mktemp -d)"
trap 'rm -rf "$root"' EXIT
make -C linux install PREFIX=/usr DESTDIR="$root"
chmod 755 "$root"
base="dist/DriveSpeed-linux-$arch"
tar -czf "$base.tar.gz" -C "$root/usr" bin share
mkdir "$root/DEBIAN"
cat > "$root/DEBIAN/control" <<META
Package: drive-speed
Version: $version
Architecture: $arch
Section: utils
Priority: optional
Maintainer: Carlos Guerrero <guerrerocarlos@users.noreply.github.com>
Homepage: https://github.com/guerrerocarlos/drive-speed
Depends: libgtk-3-0 (>= 3.22), libglib2.0-0 (>= 2.56), libc6 (>= 2.34)
Description: Measure sequential read and write speed on mounted drives
 Native GTK disk benchmark with read and write gauges.
META
dpkg-deb --root-owner-group --build "$root" "$base.deb"
