#!/bin/bash
# build-cross-irix-gcc.sh -- build the IRIX 6.5 cross toolchain on Linux:
# GNU binutils 2.23.2 + GCC 16.2.0 (C, C++, LTO) + GDB 18.1 for
# mips-sgi-irix6n32.
#
#   bash build-cross-irix-gcc.sh [config.inc]
#
# Environment:
#   JOBS=8          parallel make jobs
#   WORK=./tmp      downloads, sources, build trees, stamps
#   PREFIX=...      install prefix (default $WORK/install/$PKG_NAME)
#
# Each stage leaves a stamp in $WORK/stamps; delete a stamp (or `make clean`)
# to redo that stage. The install prefix is relocatable: the sysroot lives in
# $PREFIX/sysroot and both GCC and ld find it relative to their own location.

set -euo pipefail

TOP=$(cd "$(dirname "$0")" && pwd)
CONFIG=${1:-$TOP/config-irix65-n32.inc}
# shellcheck source=config-irix65-n32.inc
source "$CONFIG"

JOBS=${JOBS:-8}
WORK=${WORK:-$TOP/tmp}
PREFIX=${PREFIX:-$WORK/install/$PKG_NAME}
DL=$WORK/downloads
SRC=$WORK/src
BLD=$WORK/build
STAMPS=$WORK/stamps
SYSROOT=$PREFIX/sysroot

GNU_MIRROR=${GNU_MIRROR:-https://ftp.gnu.org/gnu}
GCC_INFRA_MIRROR=${GCC_INFRA_MIRROR:-https://gcc.gnu.org/pub/gcc/infrastructure}

mkdir -p "$DL" "$SRC" "$BLD" "$STAMPS" "$PREFIX"

# The stamps describe one install prefix; refuse to mix two.
if test -f "$STAMPS/prefix" && test "$(cat "$STAMPS/prefix")" != "$PREFIX"; then
    echo "error: $WORK was used for PREFIX=$(cat "$STAMPS/prefix"); run 'make clean' first" >&2
    exit 1
fi
echo "$PREFIX" > "$STAMPS/prefix"

log() { printf '\n==> %s\n' "$*"; }
die() { printf 'error: %s\n' "$*" >&2; exit 1; }
stamp_ok() { test -e "$STAMPS/$1"; }
stamp() { touch "$STAMPS/$1"; }

# Apply every *.diff / *.patch of a directory, in name order.
apply_patches() {
    local dir=$1 p
    test -d "$dir" || return 0
    for p in "$dir"/*.diff "$dir"/*.patch; do
        test -e "$p" || continue
        echo "  patch: ${p#"$TOP"/}"
        patch -p1 -s -N < "$p"
    done
}

# --- host tools ---------------------------------------------------------------
for t in gcc g++ make patch tar xz bzip2 gzip sha256sum; do
    command -v "$t" >/dev/null || die "missing host tool: $t"
done
if command -v wget >/dev/null; then
    fetch() { wget -q --show-progress -O "$1.part" "$2" && mv "$1.part" "$1"; }
elif command -v curl >/dev/null; then
    fetch() { curl -fL --progress-bar -o "$1.part" "$2" && mv "$1.part" "$1"; }
else
    die "need wget or curl"
fi

# --- 1. sources ---------------------------------------------------------------
download() {   # download <file> <url>
    local f=$1 url=$2
    if ! test -f "$DL/$f"; then
        log "download $f"
        fetch "$DL/$f" "$url"
    fi
    local want
    want=$(awk -v f="$f" '$2 == f { print $1 }' "$TOP/SHA256SUMS")
    test -n "$want" || die "$f is not listed in SHA256SUMS"
    echo "$want  $DL/$f" | sha256sum -c --quiet - || die "checksum mismatch: $DL/$f"
}

download "$BINUTILS_TARBALL" "$GNU_MIRROR/binutils/$BINUTILS_TARBALL"
download "$GCC_TARBALL" "$GNU_MIRROR/gcc/gcc-$GCC_VERSION/$GCC_TARBALL"
for f in $GCC_PREREQS; do
    download "$f" "$GCC_INFRA_MIRROR/$f"
done
download "$GDB_TARBALL" "$GNU_MIRROR/gdb/$GDB_TARBALL"

# --- 2. sysroot ---------------------------------------------------------------
if ! stamp_ok sysroot; then
    log "sysroot -> $SYSROOT"
    # A clone without git-lfs leaves a ~130 byte pointer file instead.
    case $(head -c 64 "$TOP/$SYSROOT_FILE") in
        *git-lfs*) die "$SYSROOT_FILE is a git-lfs pointer; run 'git lfs pull' first" ;;
    esac
    if test -d "$SYSROOT"; then chmod -R u+w "$SYSROOT"; rm -rf "$SYSROOT"; fi
    mkdir -p "$SYSROOT"
    tar xf "$TOP/$SYSROOT_FILE" -C "$SYSROOT"
    # The tarball has read-only directories (usr/include/cups); make the tree
    # writable so the toolchain can be deleted or re-packaged without chmod.
    chmod -R u+w "$SYSROOT"
    test -f "$SYSROOT/usr/lib32/mips3/crt1.o" || die "sysroot has no usr/lib32/mips3/crt1.o"
    # Header fixes for GCC (C99 classification macros, fenv/complex for C++,
    # _Exit); see patches/sysroot.  MIPSpro still sees the original text.
    (cd "$SYSROOT" && apply_patches "$TOP/patches/sysroot")
    stamp sysroot
fi

# --- 3. binutils --------------------------------------------------------------
if ! stamp_ok binutils; then
    log "binutils $BINUTILS_VERSION"
    rm -rf "$SRC/binutils-$BINUTILS_VERSION" "$BLD/binutils"
    tar xf "$DL/$BINUTILS_TARBALL" -C "$SRC"
    (cd "$SRC/binutils-$BINUTILS_VERSION" && apply_patches "$TOP/patches/binutils-$BINUTILS_VERSION")
    mkdir -p "$BLD/binutils"
    cd "$BLD/binutils"
    # shellcheck disable=SC2086
    "$SRC/binutils-$BINUTILS_VERSION/configure" \
        --prefix="$PREFIX" \
        --target="$TARGET_TRIPLET" \
        --with-sysroot="$SYSROOT" \
        --with-pkgversion="$PKGVERSION" \
        $BINUTILS_CONF_OPTS
    # MAKEINFO=true: texinfo >= 7 rejects the 2013 manuals ("@itemx must
    # follow @item"); the failure aborts `make install` in install-gas,
    # before ld is installed. The shipped .info files are used instead.
    make MAKEINFO=true -j "$JOBS"
    make MAKEINFO=true install
    stamp binutils
fi

# SGI's crt1.o and crtn.o carry debug info whose abbreviation tables lack the
# terminating zero. They end up in every program, and a debugger that reads on
# past the table reports nonsense: GDB broke off backtraces with "DW_FORM_strp
# pointing outside of .debug_str section". Nobody debugs them; drop it.
if ! stamp_ok sysroot-crt; then
    log "sysroot: strip the debug info of crt1.o and crtn.o"
    find "$SYSROOT/usr/lib32" "$SYSROOT/usr/lib64" -type f \( -name crt1.o -o -name crtn.o \) \
        -exec "$PREFIX/bin/$TARGET_TRIPLET-objcopy" --strip-debug {} \;
    stamp sysroot-crt
fi

# --- 4. gcc -------------------------------------------------------------------
GCC_SRC=$SRC/gcc-$GCC_VERSION
if ! stamp_ok gcc-source; then
    log "gcc $GCC_VERSION source"
    rm -rf "$GCC_SRC"
    tar xf "$DL/$GCC_TARBALL" -C "$SRC"
    cd "$GCC_SRC"
    # download_prerequisites skips archives that are already present, then
    # checks them against contrib/prerequisites.sha512 and unpacks them.
    for f in $GCC_PREREQS; do cp "$DL/$f" .; done
    ./contrib/download_prerequisites
    (cd gmp && apply_patches "$TOP/patches/gmp-6.2.1")
    (cd isl && apply_patches "$TOP/patches/isl-0.24")
    apply_patches "$TOP/patches/gcc-$GCC_VERSION"
    stamp gcc-source
fi

if ! stamp_ok gcc; then
    log "gcc $GCC_VERSION build"
    rm -rf "$BLD/gcc"
    mkdir -p "$BLD/gcc"
    cd "$BLD/gcc"
    # The sysroot lies inside the prefix, so configure marks it
    # TARGET_SYSTEM_ROOT_RELOCATABLE and the driver finds it relative to
    # itself. patches/gcc-*/10-irix-relocatable-sysroot.diff makes the IRIX
    # specs (crt1.o, crtn.o, -L/usr/lib32/...) follow it via %R.
    # shellcheck disable=SC2086
    "$GCC_SRC/configure" \
        --prefix="$PREFIX" \
        --target="$TARGET_TRIPLET" \
        --with-sysroot="$SYSROOT" \
        --with-gnu-as --with-gnu-ld \
        --with-pkgversion="$PKGVERSION" \
        $GCC_CONF_OPTS
    make -j "$JOBS"
    make install-strip
    stamp gcc
fi

# --- 5. gdb -------------------------------------------------------------------
# lib_static <file.a> <header>: the host has this static library
lib_static() {
    printf '#include <%s>\nint main (void) { return 0; }\n' "$2" | gcc -E -xc - >/dev/null 2>&1 &&
        test -f "$(gcc -print-file-name="$1")"
}
if ! stamp_ok gdb; then
    log "gdb $GDB_VERSION"
    # The iris stub describes its registers in XML, so GDB needs expat.
    lib_static libexpat.a expat.h || die "gdb needs a static libexpat (Debian/Ubuntu: libexpat1-dev)"
    rm -rf "$SRC/gdb-$GDB_VERSION" "$BLD/gdb"
    tar xf "$DL/$GDB_TARBALL" -C "$SRC"
    for f in $GDB_PREREQS; do
        tar xf "$DL/$f" -C "$SRC/gdb-$GDB_VERSION"
        d=${f%.tar.*}
        mv "$SRC/gdb-$GDB_VERSION/$d" "$SRC/gdb-$GDB_VERSION/${d%%-*}"
    done
    (cd "$SRC/gdb-$GDB_VERSION" && apply_patches "$TOP/patches/gdb-$GDB_VERSION")
    mkdir -p "$BLD/gdb"
    cd "$BLD/gdb"
    (
        # Command line editing and the TUI need curses. Link it statically, or
        # do without: the package must not depend on the host's libncurses.
        if lib_static libncursesw.a curses.h && lib_static libtinfo.a term.h; then
            export ac_cv_search_waddstr="-l:libncursesw.a -l:libtinfo.a"
            export ac_cv_search_tgetent="-l:libtinfo.a"
            curses="--with-curses --enable-tui"
        else
            echo "warning: no static ncurses (libncurses-dev): gdb without TUI" >&2
            curses="--without-curses --disable-tui"
        fi
        # shellcheck disable=SC2086
        "$SRC/gdb-$GDB_VERSION/configure" \
            --prefix="$PREFIX" \
            --target="$TARGET_TRIPLET" \
            --with-sysroot="$SYSROOT" \
            --with-pkgversion="$PKGVERSION" \
            --with-expat --with-libexpat-type=static \
            --with-static-standard-libraries \
            --with-python="$GDB_PYTHON" $curses \
            $GDB_CONF_OPTS
        make MAKEINFO=true -j "$JOBS" all-gdb
        make MAKEINFO=true install-gdb
    )
    stamp gdb
fi

# --- 6. finish ----------------------------------------------------------------
log "finish"
# binutils' `make install` does not strip its programs (GCC's install-strip
# did). Both directories hold only host executables.
for f in "$PREFIX"/bin/* "$PREFIX/$TARGET_TRIPLET"/bin/*; do
    test -f "$f" && strip "$f" 2>/dev/null || true
done
cat > "$PREFIX/BUILDINFO" <<EOF
name:      $PKG_NAME
version:   $PKGVERSION
target:    $TARGET_TRIPLET
binutils:  $BINUTILS_VERSION
gcc:       $GCC_VERSION
gdb:       $GDB_VERSION
host:      $(uname -m)-linux, $(ldd --version 2>/dev/null | head -1)
host cc:   $(gcc --version | head -1)
built:     $(date -u +%Y-%m-%dT%H:%M:%SZ)
EOF

"$PREFIX/bin/$TARGET_TRIPLET-gcc" --version | head -1
echo "installed in $PREFIX"
