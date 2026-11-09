#!/bin/bash
# Builds libtransmission and its bundled dependencies, then merges them into
# one static library: build/lib/libtransmission_all.a (linked by Package.swift).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$ROOT/Vendor/transmission"
BUILD="$ROOT/build/transmission"
OUT="$ROOT/build/lib"
ARCH="${ARCH:-$(uname -m)}"

if [ ! -f "$SRC/CMakeLists.txt" ]; then
    echo "Transmission sources are missing in Vendor/transmission." >&2
    echo "Run: git submodule update --init --recursive" >&2
    exit 1
fi

cmake -S "$SRC" -B "$BUILD" -G Ninja \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_OSX_DEPLOYMENT_TARGET=14.0 \
    -DCMAKE_OSX_ARCHITECTURES="$ARCH" \
    -DENABLE_DAEMON=OFF -DENABLE_GTK=OFF -DENABLE_QT=OFF -DENABLE_MAC=OFF \
    -DENABLE_UTILS=OFF -DENABLE_CLI=OFF -DENABLE_TESTS=OFF -DENABLE_NLS=OFF \
    -DINSTALL_WEB=OFF -DINSTALL_DOC=OFF -DREBUILD_WEB=OFF -DRUN_CLANG_TIDY=OFF \
    -DWITH_CRYPTO=ccrypto \
    -DUSE_SYSTEM_EVENT2=OFF -DUSE_SYSTEM_DEFLATE=OFF -DUSE_SYSTEM_DHT=OFF \
    -DUSE_SYSTEM_MINIUPNPC=OFF -DUSE_SYSTEM_NATPMP=OFF -DUSE_SYSTEM_UTP=OFF \
    -DUSE_SYSTEM_B64=OFF -DUSE_SYSTEM_PSL=OFF

cmake --build "$BUILD" --target transmission

LIBS=(
    "$BUILD/libtransmission/libtransmission.a"
    "$BUILD/third-party/wildmat/libwildmat.a"
    "$BUILD/third-party/libutp.bld/libutp.a"
    "$BUILD/third-party/madler-crcany/libMadlerCrcany.a"
    "$BUILD/third-party/dht.bld/pfx/lib/libdht.a"
    "$BUILD/third-party/libevent.bld/pfx/lib/libevent.a"
    "$BUILD/third-party/libevent.bld/pfx/lib/libevent_pthreads.a"
    "$BUILD/third-party/libb64.bld/src/libb64.a"
    "$BUILD/third-party/libdeflate.bld/pfx/lib/libdeflate.a"
    "$BUILD/third-party/libpsl.bld/pfx/lib/libpsl.a"
    "$BUILD/third-party/libnatpmp.bld/pfx/lib/libnatpmp.a"
    "$BUILD/third-party/miniupnp/miniupnpc.bld/pfx/lib/libminiupnpc.a"
)

mkdir -p "$OUT"
libtool -static -no_warning_for_no_symbols -o "$OUT/libtransmission_all.a" "${LIBS[@]}"
echo "Built $OUT/libtransmission_all.a"
