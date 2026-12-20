#!/bin/sh
# Builds static GMP + MPFR for iOS arm64 into ThirdParty/mpfr (not in git).
# PocketBasilisk's 68881/68040 FPU uses fpu_mpfr.cpp: the host has no 80-bit
# long double on arm64, and FPU_IEEE (host double) loses the low 11 bits of
# extended precision; the Quadra ROM's SANE then converts e.g. 600 to comp 0.
set -e
cd "$(dirname "$0")"
OUT="$PWD/ThirdParty/mpfr"
WORK="${TMPDIR:-/tmp}/pb-mpfr-build"
GMP=gmp-6.3.0;  GMP_SHA=a3c2b80201b89e68616f4ad30bc66aee4927c3ce50e33929ca819d5c43538898
MPFR=mpfr-4.2.1; MPFR_SHA=277807353a6726978996945af13e52829e3abd7a9a5b7fb2793894e18f1fcbb2
mkdir -p "$WORK" && cd "$WORK"
fetch() { [ -f "$2.tar.xz" ] || curl -fsSL -o "$2.tar.xz" "https://ftpmirror.gnu.org/$1/$2.tar.xz"
          echo "$3  $2.tar.xz" | shasum -a 256 -c -; rm -rf "$2"; tar xf "$2.tar.xz"; }
fetch gmp "$GMP" "$GMP_SHA"
fetch mpfr "$MPFR" "$MPFR_SHA"
SDK=$(xcrun --sdk iphoneos --show-sdk-path)
export CC="$(xcrun --sdk iphoneos -f clang)"
export CFLAGS="-arch arm64 -isysroot $SDK -miphoneos-version-min=15.0 -O2"
export LDFLAGS="-arch arm64 -isysroot $SDK"
(cd "$GMP" && ./configure --host=aarch64-apple-darwin --disable-assembly --disable-shared --enable-static --prefix="$OUT" && make -j8 && make install)
(cd "$MPFR" && ./configure --host=aarch64-apple-darwin --disable-shared --enable-static --with-gmp="$OUT" --prefix="$OUT" && make -j8 && make install)
rm -rf "$OUT/share" "$OUT/lib/pkgconfig" "$OUT/lib"/*.la
echo "built into $OUT"
