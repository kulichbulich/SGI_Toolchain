# CLAUDE.md — SGI_Toolchain

GCC 16.2.0 + binutils 2.23.2 + GDB 18.1 cross toolchain for IRIX 6.5
(`mips-sgi-irix6n32`) with working LTO, built from source and packaged for Linux. README.md is the
user documentation; this file is the working notes.

`doc/` (flag tuning) is compiled from measurements made elsewhere: the O2 runs
in `/media/kulich/data/prj/SGI/SGI_O2_Install` (`doc/quick_manual/cpu_benchmark.md`,
`o2_logs/sgi_benchmark/flag_tuning*/`) and `../SGI_Benchmark`. Copy numbers from
there, do not re-derive them; `doc/benchmark-results.md` "Sources" lists the
files. The universal `-mtune` choice is settled: the R5000 round 2 of
`flag_tuning_universal` ran on 2026-12-18, and both docs name u.t5ns
(`-mtune=r5000 -fno-schedule-insns`). The GCC 16.2 runs on real programs
(`o2_logs/sgug_compare/`, R10000 and R5000) add `-mno-branch-likely`.
`-flto-partition=one` is the IRIX default since patch 33, from the R5000
runs of 2026-12-19, confirmed on the R10000 the same day. 16.2.0-2
(patches 23–33) is the closed configuration: `doc/compiler-tuning.md`
"The final configuration" has its measurement against GCC 9.2 and MIPSpro
(`o2_logs/gcc16_irix_compat/final_cmp/`). `tmp/nonalias/` holds a GCC
prototype that gets the same code with the parallel link
(`DECL_NONALIASED` at WPA); the user chose patch 33 instead (2026-12-19),
so it stays a prototype. 16.2.0-3 (2026-12-29) adds patches 34–37 and GDB 18.1;
its generated code was timed against the one before only for 36 and 37.

For a release: raise `PKG_RELEASE` in the config, move the old install aside,
remove every stamp but `prefix` (the number is built into gcc, binutils and
gdb), `make`, `make package`, guest tests from `tmp/check-package`, tag, `gh
release create` with the notes of the last one as a pattern.

## Commands

```sh
make                 # build -> tmp/install/irix-gcc-16.2.0-n32 (JOBS=8 default; never more than 8)
make check           # host checks; IRIX test binaries + run-tests.sh in tmp/check
make package         # deploy/*.tar.xz, *.deb, SHA256SUMS; re-runs check.sh on the unpacked tarball
make clean           # build trees + stamps (keeps tmp/downloads and tmp/install)
```

Stages are stamped in `tmp/stamps` (`sysroot`, `binutils`, `sysroot-crt`,
`gcc-source`, `gcc`, `gdb`).
To rebuild GCC after changing a patch: `rm tmp/stamps/gcc-source tmp/stamps/gcc`;
GDB: `rm tmp/stamps/gdb`.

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
* 23–25 and sysroot `03` came from rebuilding SGUG-RSE packages (zstd,
  sqlite, lua, libjpeg-turbo) with 16.2 on o2r10k; see
  `/media/kulich/data/prj/SGI/SGI_O2_Install/o2_logs/sgug_compare/`.
  * `23-mips-insn-cost-reg-load-alt.diff` — an upstream bug in GCC 15 and
    later, unchanged in master as of 2026-12. ICE in `mips_load_store_insns`
    (`gcc_assert (MEM_P (mem))`) at -O1 and above on the low byte of a stack
    address. lua 5.3's `makeseed` hits it.
    * How: `mips_insn_cost` (new in GCC 15) asks `get_attr_insn_count`.
      Before reload, `constrain_operands` finds no register alternative for
      `(and:SI (reg $frame) (const_int 255))`, so it accepts `*and<mode>3`'s
      byte-load alternative: a memory constraint matches any register,
      because LRA could spill it.
    * Fix: before reload a register operand gives 0 insns, and the cost
      comes from the pattern.
  * `24-irix-libgcc-peel-clz.diff` — `libgcc/config/mips/t-irix-clz` adds
    `-fpeel-loops` to libgcc2.
    * MIPS III/IV have no clz, so `__clzdi2`/`__ctzdi2` use longlong.h's
      generic byte loop. At libgcc's -O2 it stays a loop.
    * zstd -19 calls `__clzdi2` after every match candidate and took 41.5 s
      instead of 28.2 s on o2r10k. SGUG's GCC 9.2 builds libgcc at -O3 and
      was faster than us.
    * check.sh asserts there is no `dsrlv` in either function.
  * `25-irix-rdynamic.diff` — `mips/irix.opt` defines `-rdynamic` and
    `iris.h` maps it to `--export-dynamic`. CMake's Linux platform files
    pass it, and IRIX GCC rejected it.
* `26-irix-pthread.diff` — `-pthread` was rejected ("unrecognized
  command-line option"). Found while preparing PGO tests.
  * pdaxrom's `iris6.h` had `%{pthread:...}` specs, but no `.opt` entry, which
    the driver needs since GCC 4.6. `mips/irix.opt` now declares it.
  * It links `-lpthread`, also with `-shared` (as on GNU/Linux).
  * It defines `_SGI_MP_SOURCE` besides `_REENTRANT`. The IRIX headers
    (`internal/errno_core.h`) make `errno` per-thread only under
    `_SGI_MP_SOURCE` or POSIX 1003.1c; otherwise it is the global variable.
    `_REENTRANT` alone changes nothing in the IRIX headers.
  * `<pthread.h>` defines `_SGI_MP_SOURCE` and, in C with the SGI API,
    re-`#define`s `errno`. So `<errno.h>` before `<pthread.h>` is harmless
    in plain C. It is not in C++ (`#define errno errno`) or with an older
    `_POSIX_C_SOURCE`. A file without `<pthread.h>` always gets the global
    one.
  * What the global costs at run time (o2r10k, 2026-12-18): libpthread's
    `_SGIPT_sched_resume` saves the outgoing thread's error with `oserror()`
    and restores the incoming one's with `setoserror()`, and libc's
    `setoserror` writes both `*__errnoaddr` and the global `errno`. So an
    `errno` that libc set survives a switch even in the global (0 of 2000
    lost); one the program set itself (`errno = 0`) does not (2000 of 2000
    lost, every round).
  * `tests/compat/pthread.c` has its errno code above `#include
    <pthread.h>`. Two threads hand the turn to each other with a condvar
    between setting `errno` and reading it, both by a failing call and by
    assignment. It is built as C and C++ with `-pthread` ("ok") and as C
    without it (`pthread-nompsrc.n32`, a control that must report the loss).
    check.sh asserts that the `-pthread` binary references only `__oserror`
    and the control `errno`. Never busy-wait or use `PTHREAD_SCOPE_SYSTEM`
    threads in a test: such a variant hung o2r10k (needed a power cycle).
    `sched_yield` does not switch process-scope threads on IRIX.
* `27-irix-gcov-posix-io.diff` — `iris6.h` defines `TARGET_POSIX_IO`.
  Found in the Doom PGO training on o2r10k (2026-12-18).
  * Without it libgcov's `create_file_directory` returns -1, so a `.gcda`
    whose directory does not exist is skipped (`profiling:<path>:Skip`) and
    the run writes no profile at all. `-fprofile-generate=DIR` and
    `GCOV_PREFIX` both name a fresh directory, so this was the normal case.
  * The same macro sets `GCOV_LOCKED`: libgcov now holds an `fcntl`
    (`F_SETLKW`) lock while it merges counters into a `.gcda`, so
    concurrent runs of one program no longer overwrite each other's counts.
    IRIX has `mkdir (path, mode)`, `access` and `fcntl`; nothing in the
    compiler proper reads the macro.
  * `tests/compat/pgo.c` writes its profile two directory levels below a
    fresh directory; libgcov must create both. check.sh asserts that the
    instrumented binary imports `fcntl` (a lock race cannot be provoked
    reliably on a uniprocessor O2). On o2r10k it passes; the same test
    built without the patch prints `Skip` and finds no directory
    (`o2_logs/gcc16_irix_compat/pgo_p27/`).
* `28-irix-no-branch-likely.diff` — no branch-likely instructions when
  optimizing for speed, for every `-mtune`. Asked for by the user after the
  SGUG and Doom measurements on both O2s (2026-12-18).
  * The R10000 predicts every branch-likely taken; each one not taken is a
    misprediction. reorg fills a slot with one whenever nothing independent
    fits and the branch is rated taken (also at exactly 50 %, "no
    prediction"); GCC 16's zstd decompressor had 2–4.5× the mispredicted
    branches of GCC 9.2's (`o2_logs/sgug_compare/README.md`, zd section).
  * GCC drops them only for tunings marked `PTF_AVOID_BRANCHLIKELY_SPEED`
    (sb1, vr5500, Loongson 2, ...); r4000/r4400, r5000 and r10000 carry no
    flag and get them at every level (the third clause of the default in
    `mips_option_override`). `mips.cc` now ORs
    `SUBTARGET_BRANCHLIKELY_TUNE_FLAGS` into the tuning's flags for that
    decision only, and `iris6.h` sets it to `PTF_AVOID_BRANCHLIKELY_SPEED`.
  * Measured with `-mno-branch-likely` (16.2.0-1 + 23–27): SGUG packages
    R10000 1.011 (`-O3 -g`) and 1.033 (universal set), R5000 0.997 and
    1.001; Doom R10000 1.011–1.037, R5000 0.989–1.011. R4400 not measured
    (there a branch-likely costs at most its annulled slot).
  * `-Os` keeps them where the tuning allows (the `mips3`/`mips4` tunings
    carry `PTF_AVOID_BRANCHLIKELY_SIZE`, so not there). An explicit
    `-mbranch-likely` wins. `-mfix-r10000` (implied by `-march=r10000`) is
    unaffected: its ll/sc loops emit `beqzl` themselves, and its
    availability check reads `target_flags_explicit`, which the patch does
    not touch.
  * libgcc and libstdc++ follow the default (before: 339 and 8603
    branch-likely). check.sh counts them in `tests/compat/branchlikely.c`
    for n32/o32/n64, the universal set and `-march=r10000` (0), with
    `-mbranch-likely` and `-Os -mtune=r5000` (> 0), and in libgcc and
    libstdc++.so (0); the guest runs both builds of the program. Against
    the toolchain before the patch, 7 of these checks fail.
  * On IRIX (o2r5k, 2026-12-18): guest tests 24/24. Doom built with the
    universal set is Cnbl's code: only 3 of 3873 functions differ
    (crtbegin's two, `__clzdi2`), and Cp28/Cnbl is 1.009 (3 rounds).
    Logs: `o2_logs/gcc16_irix_compat/branchlikely_p28/`.
* `29-pr128957-vector-arg-truncation.diff` — GCC PR middle-end/128957 (open
  upstream, reported 2026-11 with this fix as a suggestion). A 4-byte GCC
  vector (`vector_size (4)`) passed by value arrives in the high half of a
  64-bit register. `assign_parm_setup_block` moved it down with a logical
  shift and took an SImode lowpart, but on MIPS64 SImode values must be
  sign-extended (`TRULY_NOOP_TRUNCATION (SI, DI)` is false). The callee
  therefore saw `{ -1, 2 }` as a positive int. That happened at -O1 and
  above, since GCC 6, in n32 and n64.
  * Fix: when the truncation is not a no-op, `convert_to_mode` to the
    integer mode, then the lowpart (as the branch above it already does).
  * Structs are passed through memory and were never affected.
  * PR 128956, the return-value side, is little-endian only.
  * check.sh asserts `dsra` in `tests/compat/vecarg.c` (n32 -O1/-O2/-Os,
    n64 -O2), and the guest runs it at -O2 and -O1.
  * On o2r5k (2026-12-18): guest tests 26/26. The same program built
    without the patch prints `vecarg: FAIL 5`. Logs:
    `o2_logs/gcc16_irix_compat/vecarg_p29/`.
  * An unmodified 16.2.0 `mips64-linux-gnuabi64` build has the bug too, and
    this patch fixes it there (`tmp/upstream/`, drafts for Bugzilla).
* `30-irix-no-cfi-asm.diff` — `-fno-dwarf2-cfi-asm` is the IRIX default
  (`SUBTARGET_OVERRIDE_OPTIONS` in `iris6.h`, next to patch 14's line).
  Found in the C++ benchmark on o2r5k (2026-12-18); asked for by the user.
  * `mips_option_override` turns the `.cfi_*` directives off only for PIC
    code with `-mshared` (`TARGET_WRITABLE_EH_FRAME`). So `-mno-shared`, part
    of the universal flag set, let gas build `.eh_frame`, and gas 2.23.2
    encodes FDEs pc-relative (sdata4; CIE augmentations `zR`, `zPLR`).
    libgcc and libstdc++ are PIC: GCC writes their tables, with absolute
    addresses (`""`, `zPL`).
  * A program with both kinds makes libgcc's `unwind-dw2-fde.c` use
    `binary_search_mixed_encoding_fdes`, which decodes every FDE it visits.
    The cxxbench `exc` test (static libstdc++) ran 15 % slower with
    `-mno-shared` (e2/e0 0.841 at `-O3 -g`, universal set 0.854); with
    `-fno-dwarf2-cfi-asm` 1.012 and 1.007, and the code was identical
    (`o2_logs/cxxbench_r5k/`, `exc2/`, `exc3/`).
  * An explicit `-fdwarf2-cfi-asm` still wins where `mips.cc` allows it.
    The setting reaches `lto1` the same way. Code is unchanged; only the
    unwind tables (and `.debug_frame`, which GCC then writes itself) differ.
  * check.sh counts `.cfi_startproc` in `hello.cpp`'s assembly (0 at `-O2`,
    with `-mno-shared` and with the universal set; > 0 with
    `-fdwarf2-cfi-asm`) and asserts that static `-mno-shared` C++ programs
    (with and without LTO) have no `R` augmentation; the guest runs both.
    The toolchain before the patch emits 21 directives with `-mno-shared`
    and links CIEs `""`, `zPL`, `zPLR` and `zR`.
  * On o2r5k (2026-12-18): guest tests 28/28. `exc` with `-mno-shared` at
    1.011 of `-O3 -g` (0.839 before), universal set 0.979 (0.852); e9 has
    e7's instructions and e10 is e8's file. Logs:
    `o2_logs/gcc16_irix_compat/cfi_p30/`, `o2_logs/cxxbench_r5k/exc4/`.
* `31-irix-dwarf-frame-registers.diff` — `DWARF_FRAME_REGISTERS` is
  `DWARF_ALT_FRAME_RETURN_COLUMN` (66) in `iris6.h`. Found by profiling
  `exc` on o2r5k (2026-12-18, own PC sampler, `o2_logs/profiling_r5k/`).
  * libgcc's unwinder walks `DWARF_FRAME_REGISTERS + 1` columns for every
    frame (`uw_update_context_1`, `uw_install_context_1`, the context copy).
    MIPS leaves it at `FIRST_PSEUDO_REGISTER`, 188; that loop was 36 % of a
    throw. IRIX code saves only GPRs/FPRs and the return column 64.
  * Not 64 or 65: HI is DWARF 64 too, and HI's entry gives column 64 its 8
    bytes in `dwarf_reg_size_table` (n32 saves `$31` with `sd`; Pmode would
    give 4 and the unwinder would read the upper half). And
    `__builtin_init_dwarf_reg_size_table` always writes column 66
    (`DWARF_ALT_FRAME_RETURN_COLUMN`, mips.h); with 65 that overflowed the
    table by a byte (caught on the PC). Columns > 66 are ignored by
    `UNWIND_COLUMN_IN_RANGE`.
  * Only libgcc changes; `uw_update_context_1`'s loop bound is 67.
  * check.sh: `__LIBGCC_DWARF_FRAME_REGISTERS__` = 66, the size table ends
    at 66 with 8 bytes at 64, and `tests/compat/eh_regs.cpp` (all 15
    callee-saved GPRs/FPRs live across a throw through a frame that saves
    them; dynamic and static `-mno-shared`); the guest runs both. Against
    the toolchain before the patch 2 checks fail.
  * On o2r5k: guest tests 30/30; `exc` 1.674–1.681 of before at `-O3 -g`,
    `-mno-shared` and the universal set, 1.25× faster than MIPSpro (was
    1.35× slower). Logs: `o2_logs/gcc16_irix_compat/dwarfregs_p31/`,
    `o2_logs/cxxbench_r5k/exc6/`.
* `32-mips-open-code-bswap.diff` — `__builtin_bswap32/64` are expanded
  inline on MIPS without `wsbh` (MIPS I–IV, MIPS32/64 release 1). Found by
  profiling zstd decompression on o2r5k (2026-12-18): 17–18 % of it was
  libgcc's `__bswapsi2`/`__bswapdi2`, in SGUG's GCC 9.2 build as well.
  * `mips.h` `ISA_OPEN_CODE_BSWAP` (no `wsbh`, not MIPS16); `mips.cc`
    `mips_expand_bswap` writes shifts, ANDs and ORs: SImode in 9
    instructions, DImode with two masks (`0x00ff00ff00ff00ff`,
    `0x0000ffff0000ffff`) in three stages, the masks hoisted out of loops.
  * `mips.md`: `bswapsi2` also under `ISA_OPEN_CODE_BSWAP`; `bswapdi2` is
    a `define_expand` (64-bit, `wsbh` or open-coded); the old
    `define_insn_and_split` for `dsbh` is `*bswapdi2_dsbh`. HImode already
    used shifts; o32 DImode goes through `expand_doubleword_bswap`.
  * With the optab present, GCC's bswap pass also turns hand-written byte
    assembly into the expansion (sqlite 12–14 cold functions, libjpeg 5–7,
    Doom 19 of 3873 small ones; lua none).
  * check.sh: no `__bswap` call at `-O2` in n32, o32 and n64, at `-Os` and
    with the universal set; `tests/compat/bswap.c` (16/32/64-bit and a
    sign-extended 32-bit swap against a byte-by-byte reference) for n32 and
    o32; the guest runs both. Against the toolchain before the patch the 5
    "no call" checks fail.
  * On o2r5k: guest tests 32/32. zstd decompression 1.240× faster with the
    universal set and 1.223× with `-O3 -g` (5 rounds; was 6.3 % slower than
    SGUG's binary, now 16 % faster), compression 1.10–1.12×; zstd text
    +1.7–2.3 %. Logs: `o2_logs/gcc16_irix_compat/bswap_p32/`,
    `o2_logs/sgug_compare/bswap1/`.
* `33-irix-lto-partition-one.diff` — `-flto-partition=one` is the IRIX
  default (`SUBTARGET_OVERRIDE_OPTIONS` in `iris6.h`, after patch 30's
  line). Asked for by the user after the R5000 runs (2026-12-19), instead
  of the `DECL_NONALIASED` prototype.
  * The balanced partitioning promotes a variable used from two partitions
    to a hidden global; `may_be_aliased` is then true, and loops reload it
    after every store through a pointer. Doom's column and span drawers
    reload `dc_source`/`dc_colormap` and `ds_*`. With the R5000's 4-entry
    data micro-TLB that cost 7–20 % CPU (lay1), sqlite 3 % (one1r).
  * Only `lto1` reads `flag_lto_partition` (WPA, `lto/lto.cc`).
    `lto-wrapper` drops the compile-time `-flto-partition` and passes the
    link line's, so `OPTION_SET_P` sees only an explicit option there:
    `-flto-partition=balanced` on the link line still gets the parallel
    link. `-fipa-reorder-for-locality` picks its own map first, and its
    check for an explicit `-flto-partition` reads `opts_set`, which the
    patch leaves alone.
  * Cost: one ltrans job, 2–3.4× the memory of `-flto=8`
    (`o2_logs/sgug_compare/ltocost/`).
  * check.sh: `tests/lto/col_draw.c` + `col_main.c` (R_DrawColumn's
    pattern), linked with `--param lto-partitions=2 --param
    lto-min-partition=1`. The default gives 1 ltrans unit and no load in
    the loop; `-flto-partition=balanced` gives 2 units and 2 loads. The
    guest runs both. Against the toolchain before the patch the 2 default
    checks fail. The links run inside the work directory: with
    `-save-temps`, lto-wrapper names a file after the whole `-o`/`-dumpdir`
    arguments, and slashes there make `ld` fail.
  * The default link of sqlite, lua, zstd, libjpeg-turbo and Doom (the
    measured LTO objects) has the `.text`/`.data`/`.rodata` of the patch-32
    toolchain with `-flto-partition=one`, so one1r's O32 and Doom's U4o/No
    numbers apply unchanged.
  * On IRIX: iris emulator (R4400) and o2r10k (R10000), guest tests 34/34
    (2026-12-19). o2r10k comparison: Doom one partition 1.255 vs 1.179
    (MIPS III) and 1.282 vs 1.193 (universal) against GCC 9.2; SGUG
    O32/D 1.125. Logs: `o2_logs/gcc16_irix_compat/ltopart_p33/`.
* 34–35, `gdb-18.1/` and the `sysroot-crt` stage came from checking claims on
  forums.irixnet.org (thread 5027: LTO/GOT, TLS and GDB said to be broken on
  IRIX), 2026-12-24. Guest tests 46/46 in the iris emulator and on o2r10k
  (2026-12-24), and on o2r5k with patches 36 and 37 (49/49, 2026-12-29).
  The 16.2.0-2 toolchain fails `tls-cxx*` on o2r10k too. Logs and the
  native debugger tests: `o2_logs/gcc16_irix_compat/debug_tls_p35/`.
  * SGUG-RSE's native GDB 7.6.2 (installed on o2r10k 2026-12-24) debugs our programs on the O2, 16.2.0-2's too: all 7 frames of
    `bt.c`, core files, `catch throw`. No thread list; attaching to a program
    with several threads fails ("couldn't save held signals").
  * `dbx -p PID`, `showthread all` lists all pthreads and their state. `/proc`
    (`PIOCTHREAD`) sees only those in the kernel, 2 of 5 in a test; the rest
    are in libpthread's table, described by its exported `__pt_lib_info`
    (`dbxpcs` contains the name; the struct layout is not known).
  * VS Code drives the native GDB with cpptools' `pipeTransport` over ssh
    (README). `tmp/vscode-o2/`: demo project, `tools/dap.py` (runs a
    launch.json entry through OpenDebugAD7 without VS Code) and `ext/`
    (extension test that drives a real VS Code under Xvfb).
  * One access on o2r10k at `-O2`, net of the call: global 15 ns,
    `pthread_getspecific` 141, `__thread` 236, `thread_local` object 487.
* `34-thread-local-dtor-no-cxa-atexit.diff` — an upstream bug on every target
  without `__cxa_atexit` (reproduced on x86 with `-fno-use-cxa-atexit`). For
  such targets `one_static_initialization_or_destruction` leaves destructors
  to the file's `_GLOBAL__D_` function, which does nothing for thread-local
  objects: a `thread_local` at namespace scope was never destroyed. It now
  registers the destructor as with `__cxa_atexit`; for a TLS object
  `register_dtor_fn` calls `__cxa_thread_atexit` (libsupc++).
* `35-emutls-destroy-after-cxx-dtors.diff` — libgcc's emutls and libstdc++'s
  `__cxa_thread_atexit` each have a pthread key destructor. emutls ran first
  and freed the objects that the C++ destructors then used (wrong values, or
  a Bus error). `emutls_destroy` now puts itself off by one destructor round
  (`skip_destructor_rounds`, the idea of LLVM's emutls).
  * check.sh: `tests/compat/tls.c` (threads, alignment, a library's variable;
    n32, o32) and `tls.cpp` (constructors and destructors at namespace,
    function and class scope). Only `tls-cxx*` fail without the patches, and
    only the guest can tell for 35.
* `36-irix-mult-div-placement.diff` — wrong results on the R10000, found with
  SDL's triangles on o2r10k (2026-12-29). `doc/toolchain-error.md` has the
  whole story, the proof and the measurements.
  * IRIX's `init_mfhi_war`/`intrnorm` (R10000 only) looks at the instruction
    before the interrupted one. If it is a mult/div and LO holds its result,
    the return address goes back by 4, or by 8 to the branch if it is in a
    delay slot. If the program had *jumped* there after the same product
    elsewhere, a branch runs that the program never reached. reorg copies one
    mult into several delay slots, which makes this pattern.
  * MIPSpro's assembler has two rules for it (strings in
    `/usr/lib32/cmplrs/asm`): "shouldn't put mult/div in branch delay slot
    (R10K bug)" and "shouldn't have mult/div as last instruction in bb (R10K
    bug)". The patch does the same: `can_delay` is false for `hilo_result`
    insns, and `mips_separate_mult_div_from_labels` puts a nop before a label.
    `TARGET_ISOLATE_MULT_DIV` is 1 in `iris6.h`, for every -march, -mtune and
    ABI, because MIPS III code runs on the R10000 too.
  * Not covered: `-mdivide-breaks`, whose template puts the `div` into a delay
    slot itself (the default is `teq`), and hand-written assembly.
  * check.sh counts both patterns (`md`) in `tests/compat/multdiv.c`, libgcc
    and libstdc++; `objdump -dz`, because without `-z` it leaves out nops. The
    guest runs `multdiv.n32`: built with the toolchain before the patch it
    loses about 2000 counts in 3 s on o2r10k. Other processors always pass.
  * No measurable cost: SDL, SDL_mixer and mips-pseudo-simd 0.999–1.001 on
    o2r10k, 1.001 on o2r5k (there with patch 37 too).
* `37-irix-fix-r10000-default.diff` — `-mfix-r10000` for every `-march`
  (`SUBTARGET_FIX_R10000` in `iris6.h`). Asked for by the user (2026-12-29).
  * R10000 before revision 3.0: ll/sc loops may not be atomic, up to 2.6 they may
    deadlock (GCC manual). o2r10k is 2.7. The way around it is a branch-likely
    after the sc. IRIX's libc has it after 94 of 96 sc, libpthread after 14 of
    14; our libstdc++ had it after none of 857. No failure was ever seen; on a
    uniprocessor O2 there may be none.
  * Upstream, `-mfix-r10000 -mno-branch-likely` ends with "requires
    branch-likely instructions". `doc/compiler-tuning.md` recommends
    `-mno-branch-likely`, so with the default on, the patch asks only whether
    the ISA has them: the ll/sc loops keep their `beqzl`, the option is about
    all other branches. MIPS I has no ll/sc and no branch-likely: off there.
  * `nbl` in check.sh (patch 28) does not count a branch-likely right after an
    sc; `llsc` counts the sc without one. `tests/compat/atomic.cpp` checks the
    values of all operations, on the guest too.
  * On o2r10k (2026-12-29): guest tests 49/49. An atomic operation takes
    2–34 ns (0–7 cycles) longer: `fetch_add` 97 → 98 ns in MIPS III and
    95 → 112 in MIPS IV, `compare_exchange` 94 → 124, copying and destroying a
    `shared_ptr` 213 → 276. Five programs of the C++ suite: 1.000–1.003.
    SDL 0.985–1.013; SDL_mixer 0.985–1.009 (`perfex`, the same number of
    instructions per sample).
  * On o2r5k (the same day): guest tests 49/49. Atomic operations take the same
    time (`shared_ptr` in MIPS IV +6 ns), SDL and SDL_mixer 0.946–1.008, the
    C++ suite 0.997–1.002 except `abst`, which varies by 12 % between rounds.
* `tests/compat/got.c`, `gotpart.c` — more than 64 KB of GOT, no patch needed:
  ld's multi-GOT and IRIX rld work together (program and `.so`), so does
  `-mxgot`. An LTO link is one object for ld, whose GOT cannot be split; a
  *library* that exports > ~16,000 symbols then fails with "relocation
  truncated to fit: R_MIPS_GOT_DISP" (patch 33 makes that the default).
  `-mxgot` or `-flto-partition=balanced` on the link line. An LTO program is
  not affected.
* `sysroot-crt` (stage, no patch) — SGI's n32/n64 `crt1.o` and `crtn.o` carry
  debug info whose abbreviation tables have no terminator. GDB aborted
  backtraces of `-O0` programs on it ("DW_FORM_strp pointing outside of
  .debug_str section"). `objcopy --strip-debug` after binutils is built.
* `patches/gdb-18.1/01-irix6-target.diff` — `configure.tgt` refuses
  `*-*-irix*` since GDB 7.9. For remote debugging mips-tdep is all it needs.
* `patches/gdb-18.1/02-mips-unwind-same-value.diff` — upstream bug, GDB 15 and
  later (14.2 is fine). DWARF registers are cooked pseudo registers on MIPS;
  one without a CFI rule was read from the CPU instead of the inner frame, so
  a frame whose CFA is `$fp` (alloca) ended the backtrace once a callee had
  changed `$fp`. `mips_dwarf2_frame_init_reg` says "same value".
  * It depends on patch 12 too: pdaxrom's GCC, which records no return
    column, gets one frame.
  * check.sh: `tests/gdb/ministub.py` interprets `bt.c` on the host and serves
    RSP; 7 frames and their arguments at `-O0`, `-O2`, `-Os` and the
    universal set with LTO.
  * Always `set mips abi n64`: the iris stub's XML types `pc` as `code_ptr`,
    which the program's n32 ABI makes 32 bits wide, and GDB then misreads
    the packet.
  * GDB's dependencies are linked statically (expat required, ncurses if there
    is a static one). Python is off, it would tie the package to the host's
    libpython; `GDB_PYTHON=python3 make` for a local build.
* `patches/sysroot/` — applied to the staged sysroot by the build script.
  `01` hides `__restrict` macros from GCC; `02` gives GCC builtins for
  `fpclassify`/`isnan`/`isgreater`... (MIPSpro's use `__generic`),
  `extern "C"` and int-returning `fe*` in `fenv.h`, GCC's `I`/`complex` in
  `complex.h`, and `_Exit` (declared but missing in libc) as `_exit`.
  `03` handles signal handlers under C23 (GCC's default since 15).
  * The SGI API declares handlers as `void (*)()`. C23 reads that as
    `(void)`, so `signal (SIGINT, handler)` did not compile.
  * Under C23 the handlers are `void (*)(int)`: `__sigargs` in
    `sys/signal.h`, and the strict-ANSI `signal` in `internal/signal_core.h`.
  * GCC's fixincludes copies `sys/signal.h` into `include-fixed/`, so this
    patch must be applied before GCC is built (it is: the sysroot stage
    comes first).
  MIPSpro still sees the original text (`#if !defined(__GNUC__)` or a
  `__GNUC__` condition).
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

`SGI_Emu/iris` (developer build) and `iris_jit` (release binary) are iris
v2026.12.18 since 2026-12-24; the builds of 2026-11-08 are beside them as
`*.2026-11-08`. The new version still reads the old `iris.toml`. Guest tests
46/46 on both, and on the November developer build.

Live GDB: start `iris --config iris.toml --gdb-port 1234` (only the developer
build has breakpoints), send `start` to the monitor (`nc 127.0.0.1 8888`), boot
as above, then `tests/gdb/iris-bt.sh` with `bt.c` linked at
`-Wl,-Ttext-segment=0x28000000`. With `--gdb-port` iris does not exit after
IRIX has powered off: wait for "soft power-off" in its log, then stop it.

`tmp/emu/irix-sh.py` is `iris_kulich/tools/irix-sh.py` with the prompt regex
`[#$]` widened to `[#$>]`. The first headless boot relinks the kernel
("Automatically reconfiguring") because the graphics board is gone; harmless
on the scratch disk.
