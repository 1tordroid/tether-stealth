#!/bin/sh
# Builds ByeDPI for arm64 from its public source: v0.17.3 plus three later upstream fixes.
# usage: ciadpi.sh <byedpi checkout> <output file>
set -e
N="${NDK:-$LOCALAPPDATA/Android/Sdk/ndk/30.0.16248370}/toolchains/llvm/prebuilt/windows-x86_64/bin/clang.exe"
H=$(cd "$(dirname "$0")" && { pwd -W 2>/dev/null || pwd; }); P="$H/ciadpi-fixes.patch"
cd "$1"
git checkout -q --detach v0.17.3
[ "$(git rev-parse HEAD)" = "$(git rev-parse 'v0.17.3^{commit}')" ]
git apply --index "$P"
"$N" --target=aarch64-linux-android26 -O2 -fPIE -pie -fstack-protector-strong -D_FORTIFY_SOURCE=2 \
  -mbranch-protection=standard -std=c99 -D_DEFAULT_SOURCE -I. -include "$H/ciadpi-direct.h" -w \
  -s -Wl,-z,relro,-z,now -Wl,-z,noexecstack -Wl,-z,max-page-size=16384 \
  -o "$2" packets.c main.c conev.c proxy.c desync.c mpool.c extend.c
git reset -q --hard
