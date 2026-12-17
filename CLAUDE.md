# CLAUDE.md — SGI_Toolchain

GCC 16.2.0 + binutils 2.23.2 cross toolchain for IRIX 6.5 (`mips-sgi-irix6n32`)
with working LTO, built from source and packaged for Linux. README.md is the
user documentation; this file is the working notes.

`doc/` (flag tuning) is compiled from measurements made elsewhere: the O2 runs
in `/media/kulich/data/prj/SGI/SGI_O2_Install` (`doc/quick_manual/cpu_benchmark.md`,
`o2_logs/sgi_benchmark/flag_tuning*/`) and `../SGI_Benchmark`. Copy numbers from
there, do not re-derive them; `doc/benchmark-results.md` "Sources" lists the
files. The universal `-mtune` choice is open until the R5000 round 2 of
`flag_tuning_universal` has run; update both docs when it has.

## Commands

```sh
make                 # build -> tmp/install/irix-gcc-16.2.0-n32 (JOBS=8 default; never more than 8)
make check           # host checks; IRIX test binaries + run-tests.sh in tmp/check
make package         # deploy/*.tar.xz, *.deb, SHA256SUMS; re-runs check.sh on the unpacked tarball
make clean           # build trees + stamps (keeps tmp/downloads and tmp/install)
```

Stages are stamped in `tmp/stamps` (`sysroot`, `binutils`, `gcc-source`, `gcc`).
To rebuild GCC after changing a patch: `rm tmp/stamps/gcc-source tmp/stamps/gcc`.

All scratch work goes under `tmp/` (git-ignored), not `/tmp`.

## Traps

* **Never edit `build-cross-irix-gcc.sh` while a build is running.** bash reads
  a script by byte offset as it executes; inserting text shifts the rest and
  the running build resumes in the middle of a different line.
* `make check` passing is not "done". Run `tmp/check/run-tests.sh` on IRIX
  (emulator or real machine) — see below.
* The sysroot tarball is git LFS. A clone without `git lfs pull` has a 130-byte
  pointer there; the build script detects it.
* The sysroot tarball contains read-only directories (`usr/include/cups`,
  `dr-xr-xr-x`). The build script `chmod -R u+w`s the staged sysroot and
  `package.sh` tars with `--mode=u+w`; a plain `rm -rf` of an old tree fails.
* binutils 2.23.2 needs `MAKEINFO=true` (texinfo 7 rejects its manuals and the
  failure aborts `make install` before `ld` is installed).

## Why the patches exist

* `10-irix-relocatable-sysroot.diff` — pdaxrom's `iris6.h` expanded
  `TARGET_SYSTEM_ROOT` (an absolute build path) into STARTFILE/LIB/ENDFILE
  specs. `%R` follows the relocated sysroot and `--sysroot=`.
* `11-irix-debug-defaults.diff` — pdaxrom's self spec
  `%{g*: %{!gdwarf*: -gdwarf-3}}` also fired on `-g0` and turned debug info
  back on. libstdc++ assembles its pre-generated `cxx11-ios_failure-lt.s` with
  a trailing `-g0`; with debug re-enabled the driver passed `--gdwarf2` and gas
  2.23.2 died with "duplicate .debug_line sections". Replaced by
  `DWARF_VERSION_DEFAULT 3`. Same patch adds `-gno-variable-location-views`
  under `-g`: gas 2.23.2 cannot emit views, and with views on GCC writes its
  own `.debug_line` instead of `.loc`, so `gcc -g -S x.c; gcc -g -c x.s` fails
  the same way.
* `12-irix-return-column-cfi.diff` — IRIX sets `DWARF_FRAME_RETURN_COLUMN` to
  64 (for libexc); the CIE says "r64 in $31", but GCC recorded only
  `r31 at cfa-8` when a prologue saved `$31`, never r64. libgcc's unwinder
  then read return addresses from a clobbered `$31`, walked wrong frames and
  landed in the catch block with `$gp = 0` (Bus error). pdaxrom's toolchain
  has the same bug (measured: its `throw 7; catch` also dies). `reg_save` now
  mirrors every `$31` save into column 64; `check.sh` greps `r64 at cfa`.
* `13-irix-shared-libgcc.diff` — without `libgcc_s.so.1` the program and
  `libstdc++.so` each had a private hidden unwinder; a throw from
  `libstdc++.so` never saw the program's frames (`std::terminate`).
  `gcc/config.gcc` named a non-existent `mips/t-slibgcc-irix`; now `t-slibgcc`
  (driver gets `ENABLE_SHARED_LIBGCC`) plus the generic libgcc `t-slibgcc*`.
  C programs still need no `libgcc_s` (`--as-needed`); check.sh asserts it.
* `14-irix-no-indexed-fp-n32.diff` — GCC PR target/78176 (open upstream,
  unchanged in trunk as of 2026-12). `lwxc1`/`ldxc1`/`swxc1`/`sdxc1` add base
  and index in 64 bits; GCC builds the two halves with wrapping 32-bit
  `addu`/`subu`, so with 32-bit pointers the sum can be a non-sign-extended
  address and the access dies with SIGBUS. GCC 9.2's `-march=mips4` lame did
  so on both O2s; GCC 15 has the identical `mips.md` pattern. A
  `SUBTARGET_OVERRIDE_OPTIONS` in `iris6.h` makes `-mno-lxc1-sxc1` the default
  unless `-mabi=64`; an explicit `-mlxc1-sxc1` still wins. Not the configure
  switch `--without-lxc1-sxc1`: that would also disable them for n64, where
  they are correct. MIPS III code (every target library) cannot contain them.
  check.sh asserts it with `tests/pr78176/indexed.c`; those MIPS IV objects go
  to `<outdir>.mips4`, never into `<outdir>`, which is copied to the R4400
  emulator. Background: `../SGI_Benchmark/gcc92_bug.md`.
* 15–22 make GCC compatible with IRIX 6.5 and MIPSpro 7.4. They were written
  for 16.2 and checked on o2r10k (R10000, IRIX 6.5.22) against MIPSpro
  7.4.4m; the measurements and test programs are in
  `/media/kulich/data/prj/SGI/SGI_O2_Install/o2_logs/gcc16_irix_compat/`.
  check.sh tests each one (`tests/compat/`).
  * `15-irix-long-double.diff` — GCC 4.7 made TFmode IRIX's double-double
    (`mips_extended_format`); that went with IRIX support in 2012, and
    pdaxrom's `MIPS_TFMODE_FORMAT` in `iris6.h` was read by nothing, so
    `long double` was IEEE quad and IRIX libc/libm misread every value.
    Now `mips_option_override` sets the format again, and `mips_init_libfuncs`
    maps arithmetic, comparisons and conversions to libc's `__q_*` (the
    routines MIPSpro calls; arguments in `$f12/$f13`, `$f14/$f15`, result in
    `$f0/$f2`; the comparisons return 0/1, hence
    `FLOAT_LIB_COMPARE_RETURNS_BOOL`). libgcc gets only `__unordtf2`
    (`t-irix-tf`); the soft-fp TF routines are dropped for IRIX.
  * `16-irix-zero-width-field-args.diff` — PR 102024 (GCC 12) stopped
    zero-width fields from starting a GPR chunk; MIPSpro (C and C++) still
    does, so `{ double a; int : 0; double b; }` passes `b` in `$5`.
  * `17-irix-dynamic-cast-name.diff` — IRIX rld ignores symbol versions,
    and MIPSpro's `libC.so.2` exports an incompatible `__dynamic_cast`. A GCC
    program that loaded a MIPSpro C++ library using `libCio` died before
    `main`. `DYNAMIC_CAST_ASM_NAME` (`iris6.h`, used in `cp/rtti.cc`) and
    `_GLIBCXX_DYNAMIC_CAST_ASM_NAME` (`os_defines.h`, `cxxabi.h`) rename it to
    `__gxx_dynamic_cast`.
  * `18-irix-c99-libc.diff` — `elfos.h` claims no C99 library; n32/n64 libc
    and libm have it (o32 does not): `mips_irix_libc_has_function`. `iris.h`
    defines `__c99` for C99+ and C++ (the IRIX headers guard C99 with it).
    A sin/cos pair of one argument expands to libm's `__dcis`/`__rcis`
    (`CEXPI_LIBFUNC_NAME` in `iris6.h`, branch in
    `builtins.cc:expand_builtin_cexpi`) behind `|x| < 2^50` (`2^22` for
    float): beyond that, and for infinities, `__dcis` and libm's `sincos`
    return 0, so the guard falls back to separate `sin`/`cos`. long double
    claims no complex functions (it would use `cexpl`, slower than the pair).
  * `19-irix-libstdcxx-c99-config.diff` — `crossconfig.m4` hard-wired 27
    `HAVE_*` for IRIX (o32 libc lacks `strtof` etc.); now the link tests of
    `GLIBCXX_CHECK_MATH_SUPPORT`/`GLIBCXX_CHECK_STDLIB_SUPPORT` run per
    multilib (`configure` regenerated by hand from the darwin case: autoconf
    2.69 is not installed). `configure.host` links libstdc++.so with
    `-lpthread` (PR 47852: `g++ ... -lpthread` crashed). pdaxrom's
    `#ifndef sgi` around `include_next` in `c_compatibility/fenv.h` and
    `complex.h` is removed (it broke the PCH once fenv.h works).
  * `20-irix-ctype-classic-table.diff` — `ctype<char>::classic_table()`
    returned 0, so every formatted read from an `istream` dereferenced a null
    table (also in the 15.2.0-1 release). It is libc's `__ctype + 1`.
  * `21-libstdcxx-module-multilib.diff` — the o32 multilib cannot compile
    the std module (no C99 library), and libstdc++ then truncated
    `bits/std.cc`, which every multilib installs into one directory; the
    last install (o32) left `import std` broken for all. It now compiles an
    empty stub instead.
  * `22-irix-ld32-dso-linking.diff` — executables link with
    `--allow-shlib-undefined --copy-dt-needed-entries`, IRIX `ld32`'s
    behaviour: `-lGL` alone resolves `gl*` from `libGLcore.so`, whose
    `gl_INTERPRET_END` comes from the graphics driver at run time.
* `patches/sysroot/` — applied to the staged sysroot by the build script.
  `01` hides `__restrict` macros from GCC; `02` gives GCC builtins for
  `fpclassify`/`isnan`/`isgreater`... (MIPSpro's use `__generic`),
  `extern "C"` and int-returning `fe*` in `fenv.h`, GCC's `I`/`complex` in
  `complex.h`, and `_Exit` (declared but missing in libc) as `_exit`.
  MIPSpro still sees the original text (`#if !defined(__GNUC__)`).
* binutils 2.23.2 instead of 2.20.1: GCC needs ld >= 2.21 for the LTO linker
  plugin; 2.20.1 gives fat objects, collect2, and no LTO inside `.a`.
* `patches/gmp-6.2.1` also applies to the gmp 6.3.0 that GCC 16 uses.

## Testing on the emulator

`tmp/emu/iris.toml` (local, git-ignored) is a private test machine: disk = the scratch copy
`../tmp/irix65_extract/irix65.chd` (never `SGI_Emu/sgi_irix_machine/irix65.chd`),
own `nvram.bin`, NFS share `tmp/emu/share` (guest `/shared`, mounted noexec).

```sh
cd tmp/emu && ../../../SGI_Emu/iris_jit --config iris.toml > iris.log 2>&1 &
# headless drops Newport, so the PROM falls back to the serial console
# (TCP 8881) and stops in the System Maintenance Menu: answer "1".
(sleep 1; printf '1\r'; sleep 5) | nc 127.0.0.1 8881
SH="python3 irix-sh.py"     # local copy: this image's prompt ends in '>', not '#'
$SH wait --timeout 900 && $SH mount-shared
rm -rf share/check && cp -r ../check share/ && $SH --timeout 300 run 'sh /shared/check/run-tests.sh'
$SH run 'sync; /etc/shutdown -y -g0 -p' # /etc is not in PATH; never kill iris while IRIX runs
```

`tmp/emu/irix-sh.py` is `iris_kulich/tools/irix-sh.py` with the prompt regex
`[#$]` widened to `[#$>]`. The first headless boot relinks the kernel
("Automatically reconfiguring") because the graphics board is gone; harmless
on the scratch disk.
