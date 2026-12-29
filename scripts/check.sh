#!/bin/bash
# check.sh -- host-side checks of an installed (or unpacked) toolchain.
#
#   scripts/check.sh <prefix> [outdir]
#
# Compiles the programs in tests/ for every ABI, inspects the results, and
# leaves the IRIX binaries plus a guest runner (run-tests.sh) in <outdir>
# (default tmp/check). Copy <outdir> to the IRIX machine and run
# `sh run-tests.sh` there to finish the test: a toolchain is only proven once
# its output has run on IRIX.
#
# ORIG_PREFIX=<path>: also assert that this path (the build-time prefix) is
# not referenced anywhere on the driver's link line -- the relocation test
# run on an unpacked package.

set -uo pipefail

TOP=$(cd "$(dirname "$0")/.." && pwd)
PREFIX=$(cd "${1:?usage: check.sh <prefix> [outdir]}" && pwd -P)
OUT=${2:-$TOP/tmp/check}
T=mips-sgi-irix6n32
CC=$PREFIX/bin/$T-gcc
CXX=$PREFIX/bin/$T-g++
TESTS=$TOP/tests

pass=0
fail=0
ok()  { pass=$((pass + 1)); printf '  PASS  %s\n' "$1"; }
bad() { fail=$((fail + 1)); printf '  FAIL  %s\n' "$1"; }
# expect <description> <command...>: pass if the command succeeds
expect() { local d=$1; shift; if "$@" >/dev/null 2>&1; then ok "$d"; else bad "$d"; fi; }

# MIPS IV output goes to the sibling directory $M4, never into $OUT: $OUT is
# copied to the R4400 emulator, which cannot execute MIPS IV. n64 defaults to
# -mips4 (iris6.h), and tests/pr78176 is MIPS IV on purpose.
M4=$OUT.mips4
rm -rf "$OUT" "$M4"
mkdir -p "$OUT/lib32" "$OUT/work" "$M4"
OUT=$(cd "$OUT" && pwd -P)
M4=$(cd "$M4" && pwd -P)
W=$OUT/work

echo "toolchain: $PREFIX"
"$CC" --version | head -1

# --- driver / relocation --------------------------------------------------------
echo "driver:"
sysroot=$("$CC" -print-sysroot)
expect "gcc sysroot is <prefix>/sysroot ($sysroot)" \
    test "$(cd "$sysroot" 2>/dev/null && pwd -P)" = "$PREFIX/sysroot"
# ld 2.23.2 has no --print-sysroot: let it resolve a sysroot-relative (=) path.
ldlibc=$("$PREFIX/bin/$T-ld" -melf32bmipn32 -L=/usr/lib32/mips3 -lc --verbose -e 0 -o "$W/ldtest" 2>&1 |
         sed -n 's/^attempt to open \(.*libc\.so\) succeeded$/\1/p' | head -1)
expect "ld resolves =/usr/lib32 inside <prefix>/sysroot ($ldlibc)" \
    test "$(cd "$(dirname "$ldlibc")" 2>/dev/null && pwd -P)" = "$PREFIX/sysroot/usr/lib32/mips3"
"$CC" -### "$TESTS/hello.c" -o "$W/x" > "$W/driver.txt" 2>&1
expect "n32 crt1.o comes from the sysroot" \
    grep -q "$sysroot/usr/lib32/mips3/crt1.o" "$W/driver.txt"
expect "link line has no host /usr/lib32" \
    bash -c "! grep -Eq '(^|[ \"])(-L)?/usr/lib32' '$W/driver.txt'"
if test -n "${ORIG_PREFIX:-}"; then
    # "Configured with: --prefix=..." is informational; check the commands.
    expect "link line does not mention the build prefix" \
        bash -c "! grep -v '^Configured with:' '$W/driver.txt' | grep -qF '$ORIG_PREFIX'"
fi
expect "linker plugin is used (-plugin liblto_plugin.so)" \
    grep -q 'liblto_plugin.so' "$W/driver.txt"

# --- C, every ABI -----------------------------------------------------------------
echo "C:"
out() {     # out <name>: where a test binary goes (*.n64 is MIPS IV)
    case $1 in *.n64) echo "$M4/$1" ;; *) echo "$OUT/$1" ;; esac
}
build() {   # build <name> <compiler> <flags...>
    local name=$1 cc=$2; shift 2
    if "$cc" "$@" -o "$(out "$name")" >"$W/$name.log" 2>&1; then
        ok "build $name"
    else
        bad "build $name"; sed 's/^/        /' "$W/$name.log" | head -20
    fi
}
elf_has() {  # elf_has <file> <regex>: readelf -h matches
    "$PREFIX/bin/$T-readelf" -h "$(out "$1")" 2>/dev/null | grep -Eq "$2"
}
build hello-c.n32 "$CC" -O2 "$TESTS/hello.c" -lm
expect "hello-c.n32 is ELF32 big-endian MIPS EXEC" \
    bash -c "'$PREFIX/bin/$T-readelf' -h '$OUT/hello-c.n32' | grep -q 'ELF32' &&
             '$PREFIX/bin/$T-readelf' -h '$OUT/hello-c.n32' | grep -q 'big endian' &&
             '$PREFIX/bin/$T-readelf' -h '$OUT/hello-c.n32' | grep -q 'EXEC'"
expect "hello-c.n32 is N32 (abi2), mips3" elf_has hello-c.n32 'abi2.*mips3|mips3.*abi2'
expect "hello-c.n32 needs only IRIX libraries (no libgcc_s)" \
    bash -c "! '$PREFIX/bin/$T-readelf' -d '$OUT/hello-c.n32' | grep -q 'libgcc_s'"
build hello-c.o32 "$CC" -mabi=32 -O2 "$TESTS/hello.c" -lm
expect "hello-c.o32 is o32 (no abi2), mips2" \
    bash -c "'$PREFIX/bin/$T-readelf' -h '$OUT/hello-c.o32' | grep Flags | grep -v abi2 | grep -q mips2"
build hello-c.n64 "$CC" -mabi=64 -O2 "$TESTS/hello.c" -lm
expect "hello-c.n64 is ELF64" elf_has hello-c.n64 'ELF64'

# --- C++ --------------------------------------------------------------------------
echo "C++:"
build hello-cxx.n32 "$CXX" -O2 "$TESTS/hello.cpp"
build hello-cxx-static.n32 "$CXX" -O2 -static-libstdc++ -static-libgcc "$TESTS/hello.cpp"
expect "hello-cxx.n32 needs libstdc++.so.6" \
    bash -c "'$PREFIX/bin/$T-readelf' -d '$OUT/hello-cxx.n32' | grep -q 'libstdc++.so.6'"
expect "hello-cxx-static.n32 does not need libstdc++.so" \
    bash -c "! '$PREFIX/bin/$T-readelf' -d '$OUT/hello-cxx-static.n32' | grep -q 'libstdc++'"
# IRIX uses DWARF column 64 for the return address; a prologue that saves
# $31 must also record column 64, or C++ exceptions unwind into garbage.
expect "CFI saves the return address column (r64) with \$31" \
    bash -c "'$PREFIX/bin/$T-readelf' --debug-dump=frames '$OUT/hello-cxx-static.n32' | grep -q 'r64 at cfa'"
build hello-cxx.o32 "$CXX" -mabi=32 -O2 -static-libstdc++ -static-libgcc "$TESTS/hello.cpp"
build hello-cxx.n64 "$CXX" -mabi=64 -O2 "$TESTS/hello.cpp"
# Shared runtime libraries for the dynamically linked test (n32 only).
libdir=$PREFIX/$T/lib32
for l in libstdc++.so.6 libgcc_s.so.1 libatomic.so.1; do
    if test -e "$libdir/$l"; then cp -L "$libdir/$l" "$OUT/lib32/"; fi
done
expect "libstdc++.so.6 (n32) is installed" test -e "$OUT/lib32/libstdc++.so.6"
expect "libgcc_s.so.1 (n32) is installed" test -e "$OUT/lib32/libgcc_s.so.1"
expect "hello-cxx.n32 uses the shared unwinder (needs libgcc_s.so.1)" \
    bash -c "'$PREFIX/bin/$T-readelf' -d '$OUT/hello-cxx.n32' | grep -q 'libgcc_s.so.1'"

# --- LTO --------------------------------------------------------------------------
echo "LTO:"
(
    cd "$W" &&
    "$CC" -O2 -flto -c "$TESTS/lto/kern.c" -o kern.o &&
    "$CC" -O2 -flto -c "$TESTS/lto/main.c" -o main.o &&
    rm -f libkern.a &&
    "$PREFIX/bin/$T-gcc-ar" rcs libkern.a kern.o
) >"$W/lto-objs.log" 2>&1 && ok "compile -flto objects, archive with gcc-ar" \
    || { bad "compile -flto objects, archive with gcc-ar"; cat "$W/lto-objs.log"; }
expect "LTO objects are slim (__gnu_lto_slim)" \
    bash -c "'$PREFIX/bin/$T-nm' '$W/kern.o' | grep -q __gnu_lto_slim"
expect "gcc-ar archive index lists k_scale" \
    bash -c "'$PREFIX/bin/$T-gcc-nm' -s '$W/libkern.a' | grep -q 'k_scale in kern.o'"
build lto.n32 "$CC" -O2 -flto "$W/main.o" -L"$W" -lkern
expect "k_scale was inlined across TU + archive (gone from lto.n32)" \
    bash -c "! '$PREFIX/bin/$T-nm' '$OUT/lto.n32' | grep -q k_scale"
build lto-cxx.n32 "$CXX" -O2 -flto -static-libstdc++ -static-libgcc "$TESTS/hello.cpp"

# --- debug info -------------------------------------------------------------------
echo "debug:"
(
    cd "$W" &&
    "$CXX" -g -O2 -S "$TESTS/hello.cpp" -o g.s &&
    "$CXX" -g -O2 -c g.s -o g.o
) >"$W/debug.log" 2>&1 && ok "-g -S then -g -c of the .s (no duplicate .debug_line)" \
    || { bad "-g -S then -g -c of the .s"; cat "$W/debug.log"; }
build hello-c-g.n32 "$CC" -g -O2 "$TESTS/hello.c" -lm
expect "line table of hello-c-g.n32 names hello.c" \
    bash -c "'$PREFIX/bin/$T-readelf' --debug-dump=decodedline '$OUT/hello-c-g.n32' | grep -q 'hello.c'"
expect "-g defaults to DWARF 3 (IRIX dbx)" \
    bash -c "'$CC' -g -c '$TESTS/hello.c' -o '$W/g3.o' &&
             '$PREFIX/bin/$T-readelf' --debug-dump=info '$W/g3.o' | grep -m1 'Version:' | grep -qw 3"
expect "-g -g0 produces no debug info" \
    bash -c "'$CC' -g -O2 -g0 -c '$TESTS/hello.c' -o '$W/g0.o' &&
             ! '$PREFIX/bin/$T-readelf' -S '$W/g0.o' | grep -q debug_info"

# --- indexed FP loads (PR target/78176) -------------------------------------------
# With 32-bit pointers, lwxc1/ldxc1/swxc1/sdxc1 can fault on addresses GCC
# built with wrapping 32-bit arithmetic; patch 14 makes -mno-lxc1-sxc1 the
# default for n32 and o32. MIPS IV code, so everything goes to $M4.
echo "indexed FP loads (PR 78176):"
nidx() {    # nidx <file>: number of indexed FP loads/stores in its code
    "$PREFIX/bin/$T-objdump" -d "$1" 2>/dev/null | grep -cE '[[:space:]][ls][wd]xc1[[:space:]]'
}
# idx <name> <flags...>: number of indexed FP accesses, or "error"
idx() {
    local name=$1; shift
    if "$CC" -std=gnu17 -march=mips4 "$@" "$TESTS/pr78176/indexed.c" \
            -o "$M4/$name" >"$M4/$name.log" 2>&1; then
        nidx "$M4/$name"
    else
        echo error
    fi
}
n=$(idx n32.o -c -O2 -mabi=n32)
expect "n32 -march=mips4: no indexed FP loads/stores by default ($n)" test "$n" = 0
n=$(idx o32.o -c -O2 -mabi=32)
expect "o32 -march=mips4: no indexed FP loads/stores by default ($n)" test "$n" = 0
n=$(idx lto.n32 -O3 -funroll-loops -flto)
expect "n32 -march=mips4 -O3 -flto program: none after the LTO link ($n)" test "$n" = 0
n=$(idx n32-on.o -c -O2 -mabi=n32 -mlxc1-sxc1)
expect "n32 -march=mips4 -mlxc1-sxc1: the switch still enables them ($n)" test "$n" -gt 0
n=$(idx n64.o -c -O2 -mabi=64)
expect "n64 -march=mips4: keeps them, pointers are 64-bit ($n)" test "$n" -gt 0
expect "n32 -march=mips4 predefines __mips_no_lxc1_sxc1" \
    bash -c "'$CC' -march=mips4 -dM -E - </dev/null | grep -q __mips_no_lxc1_sxc1"

# --- IRIX compatibility -----------------------------------------------------------
# long double = IRIX double-double through libc's __q_* (patch 15), MIPSpro's
# argument passing after zero-width fields (16), __gxx_dynamic_cast (17), the
# C99 library and __dcis/__rcis (18), libstdc++ (19-21), OpenGL links (22),
# IRIX headers for GCC (patches/sysroot). The programs run in run-tests.sh.
echo "IRIX compatibility:"
CT=$TESTS/compat
build ldouble.n32 "$CC" -O2 "$CT/ldouble.c" -lm
build c99.n32 "$CC" -std=c99 -O2 "$CT/c99.c" -lm
build sincos.n32 "$CC" -O2 "$CT/sincos.c" -lm
build stream.n32 "$CXX" -O2 "$CT/stream.cpp"
# --compile-std-module writes gcm.cache/ into the current directory.
here=$PWD
cd "$W" && build import-std.n32 "$CXX" -std=c++23 -O2 -fmodules --compile-std-module \
    "$CT/import_std.cpp"
cd "$here" || exit 1
# cs <name> <flags...>: compile C from stdin to $W/<name>.s
cs() { local n=$1; shift; "$CC" -O2 -xc "$@" -S -o "$W/$n.s" - 2>"$W/$n.log"; }
expect "long double is IRIX double-double (__LDBL_MANT_DIG__ 106)" \
    bash -c "'$CC' -dM -E - </dev/null | grep -q '__LDBL_MANT_DIG__ 106'"
echo 'long double f (long double a, long double b) { return a + b; }' | cs ldadd
expect "long double a + b calls libc __q_add" grep -q __q_add "$W/ldadd.s"
expect "__c99 is predefined for -std=c99 and for C++" \
    bash -c "'$CC' -std=c99 -dM -E - </dev/null | grep -q '__c99 1' &&
             '$CXX' -dM -E -xc++ - </dev/null | grep -q '__c99 1'"
pair='#include <math.h>
void f (double x, double *s, double *c) { *s = sin (x); *c = cos (x); }'
echo "$pair" | cs cis
expect "n32 sin+cos pair calls libm __dcis, sin and cos beyond 2^50" \
    bash -c "grep -q __dcis '$W/cis.s' && grep -qw sin '$W/cis.s' && grep -qw cos '$W/cis.s'"
echo "$pair" | cs cis32 -mabi=32
expect "o32 sin+cos pair stays separate (o32 libm has no __dcis)" \
    bash -c "! grep -q __dcis '$W/cis32.s'"
# MIPSpro passes b of { double a; int : 0; double b; } in the GPR of its
# 64-bit chunk ($5); GCC >= 12 moved it to an FPR ($f13, PR 102024).
echo 'struct s { double a; int : 0; double b; }; double f (struct s x) { return x.b; }' | cs zw
expect "zero-width field: b is passed in GPR \$5 like MIPSpro" \
    bash -c "grep -Eq '(dmtc1|sd)[[:space:]]+\\\$5,' '$W/zw.s' && ! grep -q '\\\$f13' '$W/zw.s'"
"$CXX" -O2 -c "$CT/stream.cpp" -o "$W/stream.o" 2>/dev/null
expect "dynamic_cast calls __gxx_dynamic_cast, not __dynamic_cast" \
    bash -c "'$PREFIX/bin/$T-nm' '$W/stream.o' | grep -q ' U __gxx_dynamic_cast' &&
             ! '$PREFIX/bin/$T-nm' '$W/stream.o' | grep -q ' U __dynamic_cast'"
expect "libstdc++.so.6 defines __gxx_dynamic_cast, not __dynamic_cast" \
    bash -c "'$PREFIX/bin/$T-readelf' -W --dyn-syms '$OUT/lib32/libstdc++.so.6' | grep -q ' __gxx_dynamic_cast' &&
             ! '$PREFIX/bin/$T-readelf' -W --dyn-syms '$OUT/lib32/libstdc++.so.6' | grep -q ' __dynamic_cast'"
# IRIX programs link OpenGL with -lGL alone (gl* live in libGLcore.so).
expect "OpenGL program links with -lGL alone, like IRIX ld" \
    "$CC" -O2 "$CT/gl.c" -o "$W/gl" -lGL

# --- fixes found by rebuilding SGUG-RSE packages ----------------------------------
# The low byte of a stack address was an ICE at -O1 and above (patch 23);
# libgcc's clz helpers were a byte loop (24); C23 signal handlers in the IRIX
# headers (patches/sysroot/03); -rdynamic (25).
echo "SGUG rebuild fixes:"
for o in -O1 -O2 -O3; do
    expect "low byte of a stack address compiles at $o (no ICE)" \
        "$CC" $o -c "$CT/stack_byte.c" -o "$W/stack_byte.o"
done
build stack-byte.n32 "$CC" -O2 "$CT/stack_byte.c"
build clz.n32 "$CC" -O2 "$CT/clz.c"
# fn_asm <file> <function>: disassembly of one function
fn_asm() {
    "$PREFIX/bin/$T-objdump" -d "$1" 2>/dev/null |
        awk -v f="<$2>:" '$2 == f { p = 1; next } p && /^$/ { exit } p'
}
libgcc=$("$CC" -print-libgcc-file-name)
for f in __clzdi2 __ctzdi2; do
    fn_asm "$libgcc" $f > "$W/$f.dis"
    expect "libgcc $f (n32) is straight-line code, not a byte loop (no dsrlv)" \
        bash -c "test -s '$W/$f.dis' && ! grep -q dsrlv '$W/$f.dis'"
done
build signal.n32 "$CC" -O2 "$CT/signal.c"
expect "signal(SIGINT, void (*)(int)) compiles with -std=c23 (ISO header path)" \
    bash -c "printf '#include <signal.h>\nstatic void h (int s) { (void) s; }\nint main (void) { return signal (SIGINT, h) == SIG_ERR; }\n' |
             '$CC' -std=c23 -Werror -xc -c - -o '$W/sigiso.o'"
build rdynamic.n32 "$CC" -O2 -rdynamic "$CT/rdynamic.c"
expect "-rdynamic exports the program's functions (.dynsym has rdynamic_probe)" \
    bash -c "'$PREFIX/bin/$T-readelf' -W --dyn-syms '$OUT/rdynamic.n32' | grep -q ' rdynamic_probe$'"
expect "without -rdynamic they stay local" \
    bash -c "'$CC' -O2 '$CT/rdynamic.c' -o '$W/nordynamic' &&
             ! '$PREFIX/bin/$T-readelf' -W --dyn-syms '$W/nordynamic' | grep -q ' rdynamic_probe$'"

# --- -pthread (patch 26) -----------------------------------------------------------
# The driver rejected it.  It must link libpthread, also into shared libraries,
# and define _SGI_MP_SOURCE, without which the IRIX headers declare errno as
# one global variable in every file that does not include <pthread.h>
# (pthread.c has such functions above its #include <pthread.h>).  On IRIX,
# libpthread restores that global on a thread switch to the value libc last
# stored, so what is lost is an errno the program set itself: the guest runs
# a control built without -pthread that must report the loss.
echo "-pthread:"
echo 'int f (void) { return 0; }' > "$W/ptlib.c"
build pthread.n32 "$CC" -O2 -pthread "$CT/pthread.c"
# C++: <errno.h> defines errno as itself, so <pthread.h> cannot fix it later.
build pthread-cxx.n32 "$CXX" -O2 -pthread -x c++ "$CT/pthread.c"
expect "-pthread: no reference to the global errno (only __oserror)" \
    bash -c "! '$PREFIX/bin/$T-readelf' -W --dyn-syms '$OUT/pthread.n32' | grep -q ' errno$' &&
             '$PREFIX/bin/$T-readelf' -W --dyn-syms '$OUT/pthread.n32' | grep -q ' __oserror$'"
build pthread-nompsrc.n32 "$CC" -O2 "$CT/pthread.c" -lpthread
expect "without -pthread the same file uses the global errno (control)" \
    bash -c "'$PREFIX/bin/$T-readelf' -W --dyn-syms '$OUT/pthread-nompsrc.n32' | grep -q ' errno$'"
expect "-pthread defines _REENTRANT and _SGI_MP_SOURCE" \
    bash -c "'$CC' -pthread -dM -E -xc /dev/null > '$W/pthread-macros.txt' &&
             grep -q '#define _REENTRANT 1' '$W/pthread-macros.txt' &&
             grep -q '#define _SGI_MP_SOURCE 1' '$W/pthread-macros.txt'"
expect "-pthread links libpthread.so (no -lpthread given)" \
    bash -c "'$PREFIX/bin/$T-readelf' -d '$OUT/pthread.n32' | grep -q 'NEEDED.*libpthread.so'"
expect "-shared -pthread records libpthread.so too" \
    bash -c "'$CC' -shared -fPIC -pthread '$W/ptlib.c' -o '$W/libpt.so' &&
             '$PREFIX/bin/$T-readelf' -d '$W/libpt.so' | grep -q 'NEEDED.*libpthread.so'"
expect "g++ -pthread links" \
    "$CXX" -O2 -pthread "$TESTS/hello.cpp" -o "$W/hello-cxx-pthread"

# --- profile-guided optimization ---------------------------------------------------
# libgcov writes .gcda files on IRIX at exit and merges runs (pgo.c runs on the
# guest).  With TARGET_POSIX_IO (patch 27) it creates the missing directories
# of the .gcda path (pgo.c lets it create two) and locks the file with fcntl
# while it merges; the lock is checked here, as a reference to fcntl, because
# a race between two exiting processes cannot be provoked reliably on a
# uniprocessor.  Atomic counters (-fprofile-update=atomic, for threaded
# programs) are inline 64-bit LL/SC on n32, no libatomic.
echo "PGO:"
build pgo.n32 "$CC" -O2 -fprofile-generate -dumpdir "$W/" "$CT/pgo.c"
build pgo-atomic.n32 "$CC" -O2 -fprofile-generate -fprofile-update=atomic \
    -dumpdir "$W/" "$CT/pgo.c"
expect "atomic profile counters are lld/scd loops" \
    bash -c "'$PREFIX/bin/$T-objdump' -d '$OUT/pgo-atomic.n32' | grep -qE '\slld\s'"
expect "libgcov locks .gcda files (fcntl)" \
    bash -c "'$PREFIX/bin/$T-readelf' --dyn-syms -W '$OUT/pgo.n32' | grep -qE ' fcntl$'"

# --- branch-likely (patch 28) ----------------------------------------------------
# The R10000 predicts every branch-likely taken, so a not-taken one is a
# misprediction; patch 28 makes IRIX GCC avoid them when optimizing for speed,
# for every -mtune.  -Os keeps them where the tuning allows, -mbranch-likely
# still enables them, and -mfix-r10000 (implied by -march=r10000) still
# works.  The libraries built with the toolchain follow the default.  MIPS IV
# objects go to $M4.
echo "branch-likely (patch 28):"
BLRE='[[:space:]](beql|bnel|blezl|bgtzl|bltzl|bgezl|beqzl|bnezl|bc1tl|bc1fl)[[:space:]]'
nbl() {     # nbl <file>: branch-likely instructions in its code, without those of patch 37
    "$PREFIX/bin/$T-objdump" -d "$1" 2>/dev/null |
        awk -v re="$BLRE" '$0 ~ re && !sc { n++ } NF { sc = /[[:space:]]scd?[[:space:]]/ } END { print n + 0 }'
}
# bl <name> <flags...>: branch-likely count of branchlikely.c, or "error"
bl() {
    local name=$1; shift
    if "$CC" -std=gnu17 "$@" -c "$CT/branchlikely.c" -o "$M4/$name" \
            >"$M4/$name.log" 2>&1; then
        nbl "$M4/$name"
    else
        echo error
    fi
}
n=$(bl bl-n32.o -O2)
expect "n32 -O2 (MIPS III): no branch-likely by default ($n)" test "$n" = 0
n=$(bl bl-o32.o -O2 -mabi=32)
expect "o32 -O2: none by default ($n)" test "$n" = 0
n=$(bl bl-n64.o -O2 -mabi=64)
expect "n64 -O2: none by default ($n)" test "$n" = 0
n=$(bl bl-univ.o -O3 -funroll-loops -march=mips4 -mtune=r5000 -fno-schedule-insns)
expect "universal flag set (-march=mips4 -mtune=r5000 -O3 -funroll-loops): none ($n)" test "$n" = 0
n=$(bl bl-r10k.o -O2 -march=r10000)
expect "-march=r10000 (implies -mfix-r10000) compiles, none ($n)" test "$n" = 0
expect "-mfix-r10000 ll/sc loops keep their beqzl (the erratum workaround)" \
    bash -c "printf 'int v;\\nint add (int x) { return __sync_fetch_and_add (&v, x); }\\n' |
             '$CC' -O2 -march=r10000 -xc -c - -o '$M4/sync-r10k.o' &&
             '$PREFIX/bin/$T-objdump' -d '$M4/sync-r10k.o' | grep -qE '[[:space:]]beqzl[[:space:]]'"
n=$(bl bl-on.o -O2 -mbranch-likely)
expect "-mbranch-likely still enables them ($n)" test "$n" -gt 0
n=$(bl bl-os.o -Os -mtune=r5000)
expect "-Os -mtune=r5000 keeps them, an annulled slot saves a nop ($n)" test "$n" -gt 0
n=$(nbl "$libgcc")
expect "libgcc (n32) has no branch-likely outside ll/sc loops ($n)" test "$n" = 0
n=$(nbl "$("$CC" -print-file-name=libstdc++.so)")
expect "libstdc++.so (n32) has none either ($n)" test "$n" = 0
build branchlikely.n32 "$CC" -O2 "$CT/branchlikely.c"
build branchlikely-on.n32 "$CC" -O2 -mbranch-likely "$CT/branchlikely.c"

# --- 4-byte vector arguments (patch 29, PR middle-end/128957) ----------------------
echo "vector arguments (patch 29):"
# vsh <flags...>: right-shift instructions in lt_v2hi of vecarg.c
vsh() {
    "$CC" -std=gnu17 "$@" -S -o - "$CT/vecarg.c" 2>/dev/null |
        awk '/^lt_v2hi:/{p=1} p&&/\tdsr[al]\t/{print $1} p&&/\tjr\t/{exit}'
}
for o in -O1 -O2 -Os; do
    v=$(vsh $o)
    expect "n32 $o: vector argument extracted with dsra (${v:-none})" test "$v" = dsra
done
v=$(vsh -mabi=64 -O2)
expect "n64 -O2: vector argument extracted with dsra (${v:-none})" test "$v" = dsra
build vecarg.n32 "$CC" -O2 "$CT/vecarg.c"
build vecarg-O1.n32 "$CC" -O1 "$CT/vecarg.c"

# --- unwind tables (patch 30) ------------------------------------------------------
# GCC writes .eh_frame itself (-fno-dwarf2-cfi-asm) for every compilation.
# With .cfi_* directives, which -mno-shared used to turn on, gas 2.23.2 writes
# pc-relative FDEs (CIE augmentations "zR", "zPLR"); libgcc and libstdc++
# have absolute ones ("", "zPL"), and libgcc's unwinder searches a mix of
# both slowly (C++ exceptions 15 % slower on an R5000 O2).
echo "unwind tables (patch 30):"
ncfi() {    # ncfi <flags...>: .cfi_startproc directives in hello.cpp's assembly
    "$CXX" "$@" -S -o - "$TESTS/hello.cpp" 2>/dev/null | grep -c '^[[:space:]]*\.cfi_startproc'
}
for f in "-O2" "-O2 -mno-shared" \
         "-O3 -funroll-loops -march=mips4 -mtune=r5000 -fno-schedule-insns -mno-shared"; do
    n=$(ncfi $f)
    expect "g++ $f: no .cfi directives ($n)" test "$n" = 0
done
n=$(ncfi -O2 -mno-shared -fdwarf2-cfi-asm)
expect "-fdwarf2-cfi-asm still enables them with -mno-shared ($n)" test "$n" -gt 0
augs() {    # augs <file>: the distinct CIE augmentation strings
    "$PREFIX/bin/$T-readelf" --debug-dump=frames "$1" 2>/dev/null |
        sed -n 's/^ *Augmentation: *"\(.*\)"$/\1/p' | sort -u | tr '\n' ' '
}
build eh-noshared.n32 "$CXX" -O2 -mno-shared -static-libstdc++ -static-libgcc "$TESTS/hello.cpp"
build eh-noshared-lto.n32 "$CXX" -O2 -flto -mno-shared -static-libstdc++ -static-libgcc "$TESTS/hello.cpp"
for p in eh-noshared.n32 eh-noshared-lto.n32; do
    a=$(augs "$OUT/$p")
    expect "$p: only absolute-address CIEs, no zR/zPLR (${a% })" \
        bash -c "test -n '$a' && ! printf '%s' '$a' | grep -q R"
done

# --- unwinder columns (patch 31) ---------------------------------------------------
# libgcc's unwinder walks DWARF_FRAME_REGISTERS + 1 columns for every frame; the
# MIPS default is 188.  IRIX uses 0-66: GPRs, FPRs, the return column 64 (8
# bytes, through HI's entry), LO and DWARF_ALT_FRAME_RETURN_COLUMN (66).
echo "unwinder columns (patch 31):"
n=$("$CC" -fbuilding-libgcc -dM -E - </dev/null 2>/dev/null |
    sed -n 's/^#define __LIBGCC_DWARF_FRAME_REGISTERS__ //p')
expect "__LIBGCC_DWARF_FRAME_REGISTERS__ is 66 (${n:-none})" test "$n" = 66
printf 'extern unsigned char t[];\nvoid f (void) { __builtin_init_dwarf_reg_size_table (t); }\n' \
    > "$W/regsz.c"
"$CC" -O2 -S -o "$W/regsz.s" "$W/regsz.c" 2>/dev/null
regsz=$(awk '/li\t\$3,/ { v = $2 } /sb\t\$3,/ { split($2, a, ","); sub(/\(.*/, "", a[2]); print a[2] "=" v }' \
        "$W/regsz.s" | sed 's/\$3,//' | sort -n | tr '\n' ' ')
expect "register size table: column 64 has 8 bytes" bash -c "printf '%s' '$regsz' | grep -qw '64=8'"
expect "register size table ends at column 66 ($(printf '%s' "$regsz" | awk '{print $NF}'))" \
    bash -c "printf '%s' '$regsz' | awk '{ for (i = 1; i <= NF; i++) { split(\$i, a, \"=\"); if (a[1] > m) m = a[1] } } END { exit m != 66 }'"
# main keeps values in every callee-saved GPR and FPR across a throw through a
# frame that uses them too; the handler must see main's values.
build eh-regs.n32 "$CXX" -O2 "$CT/eh_regs.cpp"
build eh-regs-static.n32 "$CXX" -O2 -mno-shared -static-libstdc++ -static-libgcc "$CT/eh_regs.cpp"
n=$("$CXX" -O2 -S -o - "$CT/eh_regs.cpp" 2>/dev/null |
    awk '/^_ZL6middleld:/ { f = 1 } /^main:/ { f = 0 } f && /sdc1\t\$f(20|22|24|26|28|30),|\tsd\t\$(1[6-9]|2[0-3]|fp),/' | wc -l)
expect "eh_regs.cpp: middle() saves all 15 callee-saved registers ($n)" test "$n" = 15

# --- byte swaps (patch 32) ----------------------------------------------------------
# MIPS before release 2 has no wsbh: __builtin_bswap32/64 called libgcc's
# __bswapsi2/__bswapdi2 (17 % of zstd decompression on an R5000).  They are
# now expanded inline with shifts and masks.
echo "byte swaps (patch 32):"
printf 'unsigned f32 (unsigned x) { return __builtin_bswap32 (x); }\nunsigned long long f64 (unsigned long long x) { return __builtin_bswap64 (x); }\n' \
    > "$W/bswap1.c"
for f in "-O2" "-O2 -mabi=32" "-O2 -mabi=64" "-Os" \
         "-O3 -funroll-loops -march=mips4 -mtune=r5000 -fno-schedule-insns -mno-shared"; do
    n=$("$CC" $f -S -o - "$W/bswap1.c" 2>/dev/null | grep -c '__bswap')
    expect "$f: no __bswapsi2/__bswapdi2 call ($n)" test "$n" = 0
done
build bswap.n32 "$CC" -O2 "$CT/bswap.c"
build bswap.o32 "$CC" -mabi=32 -O2 "$CT/bswap.c"

# --- multiplications and divisions (patch 36) ---------------------------------------
# On an R10000 the IRIX kernel can run a branch that the program never reached
# if a mult or div is in its delay slot.  MIPSpro's assembler has two rules
# against it: no mult/div in a delay slot, and none as the last instruction of a
# basic block.
echo "mult/div placement (patch 36):"
# md <file>: "<mult and div> <in a delay slot> <directly before a jump target>";
# every section and every member of an archive has addresses of its own
md() {
    "$PREFIX/bin/$T-objdump" -dz "$1" 2>/dev/null | awk -F '\t' '
        function section(   i) {
            for (i = 1; i <= n; i++)
                if (op[i] ~ /^d?(mult|div)u?$|^madd$|^mul$/) {
                    all++
                    if (i > 1 && op[i - 1] ~ /^(b[^r]|b$|j)/) slot++
                    if (i < n && addr[i + 1] in target) last++ }
            n = 0; split ("", target) }
        /^Disassembly of section/ { section() }
        NF < 3 { next }
        { a = $1; sub (/^ +/, "", a); sub (/:.*/, "", a); addr[++n] = a; op[n] = $3
          sub (/ .*/, "", op[n])
          if (op[n] ~ /^(b|j)/ && match ($0, /[0-9a-f]+ <[^>]*>$/)) {
              x = substr ($0, RSTART); sub (/ .*/, "", x); target[x] = 1 } }
        END { section(); printf "%d %d %d", all, slot, last }'
}
for f in "-O1" "-O2" "-O3" "-Os" "-O2 -fno-reorder-blocks" "-O2 -mabi=32" "-O2 -mabi=64" \
         "-O3 -funroll-loops -march=mips4 -mtune=r5000 -fno-schedule-insns -mno-shared" \
         "-O2 -march=r10000"; do
    "$CC" $f -c "$CT/multdiv.c" -o "$M4/multdiv.o" >"$M4/multdiv.log" 2>&1 || rm -f "$M4/multdiv.o"
    set -- $(md "$M4/multdiv.o")
    expect "$f: $1 mult/div, $2 in a delay slot, $3 before a jump target" test "$1" -gt 0 -a "$2$3" = 00
done
for f in "$libgcc" "$("$CC" -print-file-name=libstdc++.so)"; do
    set -- $(md "$f") "$(basename "$f")"
    expect "$4 (n32): $1 mult/div, $2 in a delay slot, $3 before a jump target" test "$1" -gt 0 -a "$2$3" = 00
done
# These flags gave the code that loses counts on an R10000.
build multdiv.n32 "$CC" -O2 -fno-reorder-blocks "$CT/multdiv.c"

# --- ll/sc loops (patch 37) ---------------------------------------------------------
# R10000 before revision 3.0: an ll/sc loop is only safe with a branch-likely after
# the sc.  -mfix-r10000 is the default for every -march, also with
# -mno-branch-likely.
echo "ll/sc loops (patch 37):"
# llsc <file>: "<number of sc and scd> <those not followed by a branch-likely>"
llsc() {
    "$PREFIX/bin/$T-objdump" -dz "$1" 2>/dev/null | awk '
        /:\t/ { if (sc && !/[[:space:]]b(eq|ne)z?l[[:space:]]/) bad++
                sc = /[[:space:]]scd?[[:space:]]/; if (sc) n++ }
        END { printf "%d %d", n, bad }'
}
for f in "-O2" "-Os" "-O2 -mno-branch-likely" "-O2 -mabi=64" \
         "-O3 -funroll-loops -march=mips4 -mtune=r5000 -fno-schedule-insns -mno-shared" \
         "-O2 -march=r10000 -mno-branch-likely"; do
    "$CXX" $f -c "$CT/atomic.cpp" -o "$M4/atomic.o" >"$M4/atomic.log" 2>&1 || rm -f "$M4/atomic.o"
    set -- $(llsc "$M4/atomic.o")
    expect "$f: $1 sc, $2 without a branch-likely" test "$1" -gt 0 -a "$2" = 0
done
printf 'int v;\nint add (int x) { return __sync_fetch_and_add (&v, x); }\n' > "$W/sync.c"
"$CC" -O2 -mabi=32 -c "$W/sync.c" -o "$W/sync-o32.o" 2>/dev/null
expect "o32 (MIPS II): branch-likely" test "$(llsc "$W/sync-o32.o")" = "1 0"
"$CC" -O2 -mno-fix-r10000 -c "$W/sync.c" -o "$W/sync-no.o" 2>/dev/null
expect "-mno-fix-r10000: a plain branch" test "$(llsc "$W/sync-no.o")" = "1 1"
expect "-mips1 has no ll/sc and still compiles" "$CC" -O2 -mabi=32 -mips1 -c "$W/sync.c" -o "$W/sync-1.o"
for f in libstdc++.so libatomic.a; do
    set -- $(llsc "$("$CC" -print-file-name=$f)")
    expect "$f (n32): $1 sc, $2 without a branch-likely" test "$1" -gt 0 -a "$2" = 0
done
build atomic.n32 "$CXX" -O2 "$CT/atomic.cpp" -pthread
build atomic-static.n32 "$CXX" -O3 -mno-branch-likely -static-libstdc++ -static-libgcc "$CT/atomic.cpp" -pthread

# --- LTO partitions (patch 33) ------------------------------------------------------
# One LTO partition is the IRIX default.  With balanced partitions a variable
# used from two partitions becomes a hidden global, and col_draw's loop reloads
# col_source and col_map after every byte it stores, as Doom's R_DrawColumn
# did (7-20 % of Doom's CPU time on an R5000).  The params make a balanced
# link split this small program in two.
echo "LTO partitions (patch 33):"
LP="--param lto-partitions=2 --param lto-min-partition=1"
(
    cd "$W" &&
    "$CC" -O2 -flto -c "$TESTS/lto/col_draw.c" -o col_draw.o &&
    "$CC" -O2 -flto -c "$TESTS/lto/col_main.c" -o col_main.o
) >"$W/ltopart-objs.log" 2>&1 || { bad "compile tests/lto/col_*.c"; cat "$W/ltopart-objs.log"; }
# ltlink <name> <flags...>: LTO link of col_*.o, ltrans temps kept as $W/<name>-*.
# Inside $W with a plain -o: with -save-temps, lto-wrapper names a file after
# the whole -o/-dumpdir arguments, and a path with slashes there breaks ld.
ltlink() {
    local name=$1; shift
    if (cd "$W" && "$CC" -O2 -flto=2 $LP "$@" -save-temps -dumpdir "$name-" \
                         col_main.o col_draw.o -o "$name") >"$W/$name.log" 2>&1 &&
       cp "$W/$name" "$OUT/$name"; then
        ok "build $name"
    else
        bad "build $name"; sed 's/^/        /' "$W/$name.log" | head -20
    fi
}
nltrans() { grep -c '\.o$' "$W/$1-ltrans.out" 2>/dev/null; }   # ltrans units of a link
loop_lw() { # loop_lw <name>: loads inside col_draw's loop (after its first label)
    cat "$W/$1"-ltrans[0-9]*.ltrans.s 2>/dev/null |
        awk '/^col_draw[.a-z0-9]*:/ { f = 1; l = 0 } f && /^\.L[0-9]+:/ { l = 1 }
             f && /\.end\tcol_draw/ { f = 0 } f && l && /^\tlw\t/' | wc -l
}
ltlink ltopart.n32
ltlink ltopart-bal.n32 -flto-partition=balanced
n=$(nltrans ltopart.n32)
expect "default LTO link: one ltrans unit (${n:-none})" test "${n:-0}" = 1
n=$(loop_lw ltopart.n32)
expect "default LTO link: col_draw's loop loads no pointer ($n)" test "$n" = 0
n=$(nltrans ltopart-bal.n32)
expect "-flto-partition=balanced on the link line still splits it (${n:-none})" test "${n:-0}" = 2
n=$(loop_lw ltopart-bal.n32)
expect "-flto-partition=balanced: the loop reloads col_source and col_map ($n)" test "$n" = 2

# --- a GOT of more than 64 KB -------------------------------------------------------
# 24576 variables, in four parts of which no two fit into one GOT (gotpart.c).
# ld splits the GOT, and IRIX rld has to fill the secondary ones through
# relocations; the guest runs it as a program and as a shared library with a
# variable the program preempts. -mxgot keeps one GOT with 32-bit offsets.
# An LTO link is one input object for ld, whose GOT cannot be split: an
# ordinary program does not need a large one, because its variables are local
# to the link, but a library that exports them does (-mxgot, or
# -flto-partition=balanced, which gives ld several objects).
echo "GOT > 64 KB:"
gotp=()
for p in 0 1 2 3; do
    "$CC" -O1 -DPART=$p -c "$CT/gotpart.c" -o "$W/got$p.o" 2>"$W/got$p.log" & gotp+=($!)
    "$CC" -O1 -DPART=$p -mxgot -c "$CT/gotpart.c" -o "$W/gotx$p.o" 2>"$W/gotx$p.log" & gotp+=($!)
    "$CC" -O1 -DPART=$p -flto -c "$CT/gotpart.c" -o "$W/gotl$p.o" 2>"$W/gotl$p.log" & gotp+=($!)
done
wait "${gotp[@]}"
gotsz() {   # gotsz <file>: size of .got in bytes
    echo $((16#$("$PREFIX/bin/$T-readelf" -SW "$1" 2>/dev/null |
                 sed -n 's/^.* \.got  *PROGBITS  *[0-9a-f]* [0-9a-f]* \([0-9a-f]*\) .*/\1/p' | grep . || echo 0)))
}
build got.n32 "$CC" -s -O1 "$CT/got.c" "$W"/got[0-3].o
n=$(gotsz "$OUT/got.n32")
expect "got.n32 has several GOTs ($n bytes)" test "$n" -gt 196608
expect "one object that needs 24576 GOT entries (ld -r)" \
    "$CC" -r -nostdlib "$W"/gotx[0-3].o -o "$W/gotx.o"
build got-xgot.n32 "$CC" -s -O1 "$CT/got.c" "$W/gotx.o"
build got-lto.n32 "$CC" -s -O1 -flto "$CT/got.c" "$W"/gotl[0-3].o
n=$(gotsz "$OUT/got-lto.n32")
expect "LTO program: the GOT is small ($n bytes)" test "$n" -gt 0 -a "$n" -lt 4096
gotlib() {  # gotlib <name> <flags and objects...>: lib<name>.so and <name>.n32
    local name=$1; shift
    if "$CC" -s -O1 -shared "$@" -o "$OUT/lib32/lib$name.so" >"$W/lib$name.log" 2>&1; then
        ok "build lib$name.so"
    else
        bad "build lib$name.so"; sed 's/^/        /' "$W/lib$name.log" | head -4
    fi
    build "$name.n32" "$CC" -s -O1 -DPREEMPT "$CT/got.c" -L"$OUT/lib32" "-l$name"
}
gotlib got-so "$W"/got[0-3].o
gotlib got-so-ltoxgot -flto -mxgot "$W"/gotl[0-3].o
gotlib got-so-ltobal -flto=4 -flto-partition=balanced "$W"/gotl[0-3].o

# --- thread-local storage (patches 34 and 35) ---------------------------------------
# IRIX has no TLS for GCC, libgcc emulates it (emutls). Without __cxa_atexit
# in libc GCC never registered the destructors of namespace-scope thread_local
# objects (34), and libgcc freed the variables before libstdc++ ran the
# destructors it did know about (35; only the guest can tell).
echo "thread-local storage:"
build tls.n32 "$CC" -O2 -pthread "$CT/tls.c"
build tls.o32 "$CC" -mabi=32 -O2 -pthread "$CT/tls.c"
expect "libtls.so, a library with a thread-local variable" \
    "$CC" -O2 -pthread -shared -DTLS_LIB "$CT/tls.c" -o "$OUT/lib32/libtls.so"
build tls-lib.n32 "$CC" -O2 -pthread -DTLS_USE_LIB "$CT/tls.c" -L"$OUT/lib32" -ltls
build tls-cxx.n32 "$CXX" -O2 -pthread "$CT/tls.cpp"
build tls-cxx-static.n32 "$CXX" -O2 -pthread -mno-shared -static-libstdc++ -static-libgcc "$CT/tls.cpp"
expect "a namespace-scope thread_local registers its destructor (__cxa_thread_atexit)" \
    bash -c "printf 'struct T { ~T (); };\\nthread_local T t;\\nT *f () { return &t; }\\n' |
             '$CXX' -O2 -xc++ -c - -o '$W/tldtor.o' &&
             '$PREFIX/bin/$T-nm' '$W/tldtor.o' | grep -q ' U __cxa_thread_atexit'"

# --- gdb ----------------------------------------------------------------------------
# Backtraces through bt.c's frames, from a program that tests/gdb/ministub.py
# interprets on the host. GDB took callee-saved registers that a frame does not
# mention from the CPU instead of from the inner frame (patches/gdb-18.1/02),
# and SGI's crt1.o/crtn.o have broken debug info, which the build removes.
# The CFI in the program has to be right as well (patch 12).
echo "gdb:"
GDB=$PREFIX/bin/$T-gdb
expect "$T-gdb runs" "$GDB" -batch -nx -ex 'show version'
crtdbg=$(find "$sysroot/usr/lib32/" "$sysroot/usr/lib64/" \( -name crt1.o -o -name crtn.o \) \
              -exec "$PREFIX/bin/$T-readelf" -SW {} \; | grep -c '\.debug_')
expect "crt1.o and crtn.o have no debug info ($crtdbg sections)" test "$crtdbg" = 0
frames='bt_stop saves_all by_pointer uses_alloca big_frame plain main'
if command -v python3 >/dev/null; then
    for f in "-O0" "-O2" "-Os" "-O3 -funroll-loops -mno-shared -flto"; do
        # shellcheck disable=SC2086
        "$CC" -g $f "$TESTS/gdb/bt.c" -o "$W/bt" >"$W/bt.log" 2>&1
        bash "$TESTS/gdb/host-bt.sh" "$GDB" "$W/bt" >"$W/bt$f.txt" 2>&1
        got=$(sed -n 's/^#[0-9]* *\(0x[0-9a-f]* in \)\{0,1\}\([a-z_]*\) (.*/\2/p' "$W/bt$f.txt" | xargs)
        expect "$f: the backtrace reaches main ($(echo "$got" | wc -w) of 7 frames)" test "$got" = "$frames"
        # Frame n has depth 6-n; an optimized program may not know it.
        wrong=$(sed -n 's/^#\([0-9]*\) .*(depth=\([^)]*\)).*/\1 \2/p' "$W/bt$f.txt" |
                awk -v o0="$(test "$f" = -O0 && echo 1)" \
                    '$2 == "<optimized" && !o0 { next } $1 + $2 != 6 { n++ } END { print n + 0 }')
        expect "$f: the arguments it shows are right ($wrong wrong)" test "$wrong" = 0
    done
else
    echo "  SKIP  backtraces: no python3"
fi
build bt.n32 "$CC" -O2 -g "$TESTS/gdb/bt.c"

# --- guest runner -----------------------------------------------------------------
# Expected output comes from the same sources built for the host.
host_c=$(gcc -O2 "$TESTS/hello.c" -lm -o "$W/host-c" 2>/dev/null && "$W/host-c")
host_cxx=$(g++ -O2 "$TESTS/hello.cpp" -o "$W/host-cxx" 2>/dev/null && "$W/host-cxx")
host_lto=$(gcc -O2 "$TESTS/lto/main.c" "$TESTS/lto/kern.c" -o "$W/host-lto" 2>/dev/null && "$W/host-lto")
host_c99=$(gcc -std=c99 -O2 "$CT/c99.c" -lm -o "$W/host-c99" 2>/dev/null && "$W/host-c99")
host_stream=$(g++ -O2 "$CT/stream.cpp" -o "$W/host-stream" 2>/dev/null && "$W/host-stream")
host_ltopart=$(gcc -O2 "$TESTS/lto/col_main.c" "$TESTS/lto/col_draw.c" -o "$W/host-ltopart" 2>/dev/null && "$W/host-ltopart")

cat > "$OUT/run-tests.sh" <<EOF
#!/bin/sh
# Generated by SGI_Toolchain scripts/check.sh -- run on IRIX: sh run-tests.sh
# Copies everything to /tmp first (NFS shares are often mounted noexec).
SRC=\`dirname \$0\`
W=/tmp/irix-gcc-check
rm -rf \$W
mkdir -p \$W/lib32
cp \$SRC/*.n32 \$SRC/*.o32 \$W/
cp \$SRC/lib32/* \$W/lib32/ 2>/dev/null
chmod a+x \$W/*.n32 \$W/*.o32
cd \$W
LD_LIBRARYN32_PATH=\$W/lib32
export LD_LIBRARYN32_PATH
fail=0
t() {
    got=\`./\$1 2>&1\`
    if [ "\$got" = "\$2" ]; then
        echo "PASS \$1"
    else
        echo "FAIL \$1"
        echo "     got:      \$got"
        echo "     expected: \$2"
        fail=1
    fi
}
t hello-c.n32          '$host_c'
t hello-c-g.n32        '$host_c'
t hello-c.o32          '$host_c'
t hello-cxx.n32        '$host_cxx'
t hello-cxx-static.n32 '$host_cxx'
t hello-cxx.o32        '$host_cxx'
t lto.n32              '$host_lto'
t lto-cxx.n32          '$host_cxx'
t ldouble.n32          'long double: ok'
t c99.n32              '$host_c99'
t sincos.n32           'sincos: ok'
t stream.n32           '$host_stream'
t import-std.n32       'import std: 3.75 1.5'
t stack-byte.n32       'stack byte: ok'
t clz.n32              'clz: ok'
t signal.n32           'signal: ok'
t rdynamic.n32         'rdynamic: ok'
t pthread.n32          'pthread: ok'
t pthread-cxx.n32      'pthread: ok'
t pthread-nompsrc.n32  'pthread: errno lost across a thread switch'
t pgo.n32              'pgo: ok'
t pgo-atomic.n32       'pgo: ok'
t branchlikely.n32    'branchlikely: ok 2240181649'
t branchlikely-on.n32 'branchlikely: ok 2240181649'
t vecarg.n32          'vecarg: ok'
t vecarg-O1.n32       'vecarg: ok'
t eh-noshared.n32     '$host_cxx'
t eh-noshared-lto.n32 '$host_cxx'
t eh-regs.n32         'eh regs: ok'
t eh-regs-static.n32  'eh regs: ok'
t bswap.n32           'bswap: ok'
t bswap.o32           'bswap: ok'
t multdiv.n32         'multdiv: ok'
t atomic.n32          'atomic: ok'
t atomic-static.n32   'atomic: ok'
t ltopart.n32         '$host_ltopart'
t ltopart-bal.n32     '$host_ltopart'
t got.n32             'got: ok'
t got-xgot.n32        'got: ok'
t got-lto.n32         'got: ok'
t got-so.n32          'got: ok'
t got-so-ltoxgot.n32  'got: ok'
t got-so-ltobal.n32   'got: ok'
t tls.n32             'tls: ok'
t tls.o32             'tls: ok'
t tls-lib.n32         'tls: ok'
t tls-cxx.n32         'tls-cxx: ok'
t tls-cxx-static.n32  'tls-cxx: ok'
t bt.n32              'bt: ok'
if [ \$fail = 0 ]; then echo "ALL GUEST TESTS PASSED"; else echo "GUEST TESTS FAILED"; fi
exit \$fail
EOF
chmod +x "$OUT/run-tests.sh"
# Keep the work directory (logs, objects) only when something failed.
if test "$fail" -eq 0; then rm -rf "$W" "$M4"; fi

echo
echo "host checks: $pass passed, $fail failed"
echo "guest test:  copy $OUT to IRIX and run 'sh run-tests.sh'"
test "$fail" -eq 0
