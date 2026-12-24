# config-irix65-n32.inc -- IRIX 6.5, MIPS, N32 ABI (default), big-endian.
#
# Sourced by build-cross-irix-gcc.sh. Any variable can be overridden from the
# environment, e.g. `JOBS=4 PREFIX=/opt/irix-gcc-n32 make`.

TARGET_TRIPLET=mips-sgi-irix6n32

# IRIX 6.5 headers and libraries (o32 /usr/lib, n32 /usr/lib32, n64 /usr/lib64).
# Installed as <prefix>/sysroot, which keeps the toolchain relocatable.
SYSROOT_FILE=files/irix65-dev.tar.xz

PKG_RELEASE=2
PKG_NAME=irix-gcc-16.2.0-n32
PKGVERSION="SGI_Toolchain 16.2.0-${PKG_RELEASE} LTO"

# --- binutils ----------------------------------------------------------------
# 2.23.2, not pdaxrom's 2.20.1: GCC needs GNU ld >= 2.21 for the LTO linker
# plugin (gcc/configure.ac). With 2.20.1 GCC silently falls back to fat objects
# run through collect2, which never looks inside .a archives.
# 2.23.2 is the version sgug-rse uses for its IRIX GCC 9.2.
BINUTILS_VERSION=2.23.2
BINUTILS_TARBALL=binutils-${BINUTILS_VERSION}.tar.gz
# --enable-plugins gives ar/nm/ranlib plugin support. Without it an archive of
# slim LTO objects has no symbol index, and linking against it fails with
# "undefined reference".
BINUTILS_CONF_OPTS="--enable-plugins --enable-multilib --disable-nls --disable-werror"

# --- gcc ---------------------------------------------------------------------
GCC_VERSION=16.2.0
GCC_TARBALL=gcc-${GCC_VERSION}.tar.xz
# Libraries GCC builds in-tree (versions pinned by contrib/download_prerequisites).
GCC_PREREQS="gmp-6.3.0.tar.bz2 mpfr-4.2.2.tar.bz2 mpc-1.3.1.tar.gz isl-0.24.tar.bz2"
# --without-zstd: LTO bytecode is compressed with the bundled zlib, so lto1
# does not depend on the host's libzstd.
GCC_CONF_OPTS="--enable-languages=c,c++,lto --enable-lto --enable-multilib --disable-nls --disable-libssp --disable-werror --without-zstd"

# --- gdb ---------------------------------------------------------------------
# For remote targets: a GDB stub, such as the one of the iris emulator.
GDB_VERSION=18.1
GDB_TARBALL=gdb-${GDB_VERSION}.tar.xz
# Built in-tree and linked statically, like GCC's. A subset of GCC_PREREQS.
GDB_PREREQS="gmp-6.3.0.tar.bz2 mpfr-4.2.2.tar.bz2"
# Python would tie the package to the build host's libpython3.x, so it is off;
# GDB_PYTHON=python3 builds with it (libstdc++ pretty-printers), for local use.
GDB_PYTHON=${GDB_PYTHON:-no}
GDB_CONF_OPTS="--disable-sim --disable-gdbserver --disable-inprocess-agent --disable-binutils --disable-ld --disable-gold --disable-gas --disable-gprof --disable-gprofng --disable-nls --disable-werror --disable-source-highlight --without-guile --without-debuginfod --without-babeltrace --without-intel-pt --without-xxhash --without-lzma --without-zstd --without-amd-dbgapi"
