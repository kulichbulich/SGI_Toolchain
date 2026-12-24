#!/bin/bash
# package.sh -- package an installed toolchain into deploy/:
#
#   <name>-linux-<arch>.tar.xz   relocatable tarball, unpack anywhere
#   <deb-name>_<ver>_<arch>.deb  Debian/Ubuntu package, installs into /opt/<name>
#   SHA256SUMS
#
#   scripts/package.sh [config.inc]
#
# Then the tarball is unpacked into a different directory and scripts/check.sh
# runs against that copy with ORIG_PREFIX set, proving the package is complete
# and does not depend on the build-time prefix.

set -euo pipefail

TOP=$(cd "$(dirname "$0")/.." && pwd)
CONFIG=${1:-$TOP/config-irix65-n32.inc}
# shellcheck source=../config-irix65-n32.inc
source "$CONFIG"

WORK=${WORK:-$TOP/tmp}
PREFIX=${PREFIX:-$WORK/install/$PKG_NAME}
DEPLOY=${DEPLOY:-$TOP/deploy}
JOBS=${JOBS:-8}
MAINTAINER=${MAINTAINER:-SGI_Toolchain <sgi-toolchain@localhost.invalid>}
DEB_NAME=${DEB_NAME:-irix-gcc-n32}

test -x "$PREFIX/bin/$TARGET_TRIPLET-gcc" || { echo "no toolchain in $PREFIX; run make first" >&2; exit 1; }

ARCH=$(uname -m)
case $ARCH in
    x86_64)  DEB_ARCH=amd64 ;;
    aarch64) DEB_ARCH=arm64 ;;
    *)       DEB_ARCH=$ARCH ;;
esac
VERSION=$GCC_VERSION-$PKG_RELEASE
DIRNAME=$(basename "$PREFIX")
TARBALL=$PKG_NAME-linux-$ARCH.tar.xz
DEB=${DEB_NAME}_${VERSION}_${DEB_ARCH}.deb
STAGE=$WORK/pkg

# chmod first: a stage left by a failed run may contain read-only directories.
rmtree() { if test -e "$1"; then chmod -R u+w "$1"; rm -rf "$1"; fi; }

rmtree "$STAGE"
mkdir -p "$STAGE" "$DEPLOY"

# --- files added to the package root -------------------------------------------
cp "$TOP/scripts/env.sh" "$PREFIX/env.sh"
cp "$TOP/deploy/README.md" "$PREFIX/README.md"

# --- tarball ------------------------------------------------------------------------
# *.la files are left out: libtool archives hard-code the build prefix
# (Debian drops them for the same reason).
echo "==> $DEPLOY/$TARBALL"
tar -C "$(dirname "$PREFIX")" --exclude='*.la' \
    --owner=0 --group=0 --numeric-owner --sort=name --mode=u+w \
    -cf - "$DIRNAME" | xz -T"$JOBS" -9 > "$DEPLOY/$TARBALL.part"
mv "$DEPLOY/$TARBALL.part" "$DEPLOY/$TARBALL"

# --- deb ----------------------------------------------------------------------------
if command -v dpkg-deb >/dev/null; then
    echo "==> $DEPLOY/$DEB"
    D=$STAGE/deb
    OPT=/opt/$PKG_NAME
    mkdir -p "$D/opt" "$D/etc/profile.d" "$D/DEBIAN"
    # Hard links: no extra disk space.
    cp -al "$PREFIX" "$D$OPT"
    find "$D$OPT" -name '*.la' -delete
    cat > "$D/etc/profile.d/$PKG_NAME.sh" <<EOF
# Added by the $DEB_NAME package: IRIX 6.5 cross toolchain on PATH.
case ":\$PATH:" in
    *":$OPT/bin:"*) ;;
    *) PATH="\$PATH:$OPT/bin"; export PATH ;;
esac
EOF
    # Runtime dependencies of the host programs: the shared libraries they
    # need, and the newest GLIBC_x.y symbol version any of them uses.
    mapfile -t hostbins < <(find "$D$OPT/bin" "$D$OPT/libexec" "$D$OPT/$TARGET_TRIPLET/bin" \
                                -type f -print0 | xargs -0 file -N | awk -F': ' '/ELF/ { print $1 }')
    glibc=$(objdump -T "${hostbins[@]}" 2>/dev/null |
            grep -o 'GLIBC_[0-9.]*' | sed 's/GLIBC_//' | sort -uV | tail -1)
    needed=$(objdump -p "${hostbins[@]}" 2>/dev/null | awk '$1 == "NEEDED" { print $2 }' | sort -u)
    depends="libc6 (>= $glibc)"
    for lib in $needed; do
        case $lib in
            libc.so.6|libm.so.6|libdl.so.2|libpthread.so.0|ld-linux*) ;;
            libz.so.1)      depends="$depends, zlib1g" ;;
            libzstd.so.1)   depends="$depends, libzstd1" ;;
            libstdc++.so.6) depends="$depends, libstdc++6" ;;
            libgcc_s.so.1)  depends="$depends, libgcc-s1" ;;
            *) echo "unexpected host library dependency: $lib" >&2; exit 1 ;;
        esac
    done
    echo "host programs: ${#hostbins[@]}, libraries: $(echo "$needed" | xargs), glibc >= $glibc"
    size=$(du -sk "$D" | cut -f1)
    cat > "$D/DEBIAN/control" <<EOF
Package: $DEB_NAME
Version: $VERSION
Architecture: $DEB_ARCH
Maintainer: $MAINTAINER
Installed-Size: $size
Depends: $depends
Section: devel
Priority: optional
Description: GCC $GCC_VERSION cross compiler for SGI IRIX 6.5 (MIPS, N32) with LTO
 Cross toolchain for $TARGET_TRIPLET: GCC $GCC_VERSION (C, C++, LTO with
 linker plugin), GNU binutils $BINUTILS_VERSION and GDB $GDB_VERSION for remote
 targets, plus the IRIX 6.5 headers and libraries (sysroot) for the o32, n32
 (default) and n64 ABIs.
 .
 Installed into $OPT; /etc/profile.d adds $OPT/bin to PATH.
EOF
    dpkg-deb --root-owner-group --threads-max="$JOBS" -Zxz --build "$D" "$DEPLOY/$DEB" >/dev/null
    dpkg-deb --field "$DEPLOY/$DEB" Package Version Architecture Depends Installed-Size
else
    echo "dpkg-deb not found: skipping the .deb"
fi

# --- checksums ------------------------------------------------------------------------
(cd "$DEPLOY" && sha256sum -- *.tar.xz *.deb 2>/dev/null > SHA256SUMS || true)
cat "$DEPLOY/SHA256SUMS"

# --- relocation test: unpack the tarball somewhere else and check that copy --------
echo "==> relocation test"
mkdir -p "$STAGE/unpacked/elsewhere"
tar -C "$STAGE/unpacked/elsewhere" -xJf "$DEPLOY/$TARBALL"
ORIG_PREFIX=$PREFIX bash "$TOP/scripts/check.sh" \
    "$STAGE/unpacked/elsewhere/$DIRNAME" "$WORK/check-package"
rmtree "$STAGE"
ls -l "$DEPLOY"
