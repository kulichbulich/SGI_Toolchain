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

rm -rf "$OUT"
mkdir -p "$OUT/lib32" "$OUT/work"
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
build() {   # build <name> <compiler> <flags...>
    local name=$1 cc=$2; shift 2
    if "$cc" "$@" -o "$OUT/$name" >"$W/$name.log" 2>&1; then
        ok "build $name"
    else
        bad "build $name"; sed 's/^/        /' "$W/$name.log" | head -20
    fi
}
elf_has() {  # elf_has <file> <regex>: readelf -h matches
    "$PREFIX/bin/$T-readelf" -h "$OUT/$1" 2>/dev/null | grep -Eq "$2"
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

# --- guest runner -----------------------------------------------------------------
# Expected output comes from the same sources built for the host.
host_c=$(gcc -O2 "$TESTS/hello.c" -lm -o "$W/host-c" 2>/dev/null && "$W/host-c")
host_cxx=$(g++ -O2 "$TESTS/hello.cpp" -o "$W/host-cxx" 2>/dev/null && "$W/host-cxx")
host_lto=$(gcc -O2 "$TESTS/lto/main.c" "$TESTS/lto/kern.c" -o "$W/host-lto" 2>/dev/null && "$W/host-lto")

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
if [ \$fail = 0 ]; then echo "ALL GUEST TESTS PASSED"; else echo "GUEST TESTS FAILED"; fi
exit \$fail
EOF
chmod +x "$OUT/run-tests.sh"
# Keep the work directory (logs, objects) only when something failed.
if test "$fail" -eq 0; then rm -rf "$W"; fi

echo
echo "host checks: $pass passed, $fail failed"
echo "guest test:  copy $OUT to IRIX and run 'sh run-tests.sh'"
test "$fail" -eq 0
