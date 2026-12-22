#!/bin/bash
set -eu
# Build a private interpreter. Do not pick up Homebrew libraries on the build Mac.
export MACOSX_DEPLOYMENT_TARGET=13.0
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
export LC_ALL=C
work=$1
mkdir -p "$work"
cd "$work"
if [ ! -f gs.tar.xz ]; then
  curl -fLsS 'https://github.com/ArtifexSoftware/ghostpdl-downloads/releases/download/gs10080/ghostpdl-10.08.0.tar.xz' -o gs.tmp
  mv gs.tmp gs.tar.xz
fi
echo '94943e3c4adb7115d132b3c28b913672f2e62e6a9d802f7e754e716b1634174a  gs.tar.xz' | shasum -a 256 -c -
if [ ! -d ghostpdl-10.08.0 ]; then tar -xf gs.tar.xz; fi
cd ghostpdl-10.08.0
./configure --prefix=/nonexistent/eps2pdf --disable-fontconfig --disable-cups --disable-gtk --disable-dbus --disable-contrib --without-x --without-libidn --without-libpaper --without-tesseract --enable-mkromfs-quiet --with-drivers=pdfwrite,eps2write,png16m
make -j6 gs
otool -L bin/gs
if otool -L bin/gs | tail -n +2 | grep -vE '^[[:space:]]+/(usr/lib|System/Library)/'; then exit 1; fi
bin/gs -h
