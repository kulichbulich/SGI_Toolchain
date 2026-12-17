# Compiler flags for fast IRIX code: what was measured on real O2s

This guide covers which GCC 15 flags make IRIX programs faster, by how much,
and what to avoid. Every number here was measured on two real SGI O2s
(R5000 and R10000) running IRIX 6.5.22m, in December 2026, using the programs
of the `SGI_Benchmark` suite. [benchmark-results.md](benchmark-results.md) has
the full tables, the method and the sources.

## Contents

- [Recommended flags](#recommended-flags)
- [Does this apply to SGI_Toolchain?](#does-this-apply-to-sgi_toolchain)
- [The flags one by one](#the-flags-one-by-one)
- [Flags that did not help](#flags-that-did-not-help)
- [Flags that change results](#flags-that-change-results)
- [Profile-guided optimisation (PGO)](#profile-guided-optimisation-pgo)
- [Correctness traps](#correctness-traps)
- [Where GCC still loses to MIPSpro](#where-gcc-still-loses-to-mipspro)
- [Reading benchmark numbers on IRIX](#reading-benchmark-numbers-on-irix)
- [Open questions](#open-questions)

## Recommended flags

The baseline (1.000) is the suite's LTO build,
`-march=mips3 -O3 -flto -ffp-contract=off`. "Geomean" is the geometric mean,
over six programs (lame, kernels, dhrystone, whetstone, linpack, stream), of the
speed relative to the baseline on the same machine. Higher is better.

| Machine | Flags | Measured gain |
| --- | --- | --- |
| **R5000 and R10000** (one binary for both) | `-march=mips4 -mtune=r5000 -fno-schedule-insns -O3 -funroll-loops -mno-shared -flto -ffp-contract=off` | R5000 **1.168**, R10000 **1.134**. lame: 63.1 → 56.0 s (R5000), 35.9 → 30.9 s (R10000). |
| R5000 only | `-march=r5000 -O3 -funroll-loops -mno-shared -flto -ffp-contract=off` | R5000 1.166–1.171. lame 63.4 → 55.2 s. |
| R10000 only, lame-like code | `-march=mips4 -mtune=sb1 -fno-schedule-insns -O3 -funroll-loops -mno-shared -flto -ffp-contract=off` | R10000 1.132. Fastest lame measured: 28.30 s. |
| Any IRIX 6.5 machine, including the R4000/R4400 Indy | `-march=mips3 -O3 -funroll-loops -mno-shared -flto -ffp-contract=off` | R5000 1.087, R10000 1.075. **No R4400 measurements exist.** |

- **Pass the same flags when linking.** With `-flto`, code is generated at link
  time, and all measurements passed the complete flag set to the link step too.
- **Use the LTO wrappers for archives.** Build static libraries with
  `mips-sgi-irix6n32-gcc-ar` and `-gcc-ranlib`, as the [README](../README.md)
  explains. Plain `ar` writes no LTO symbol index.
- **`-march=r5000` is the same as `-march=mips4 -mtune=r5000`.** The two give
  byte-identical binaries. So the R5000-only row is the first row without
  `-fno-schedule-insns`, which made no difference on the R5000.
- **MIPS IV builds do not run on R4000/R4400 CPUs** (Indy, Indigo2 R4400, and
  the `iris` emulator). For those machines, stay on `-march=mips3`.
- **These are C results.** C++ was not measured with these flags.
  `-mno-shared` with a dynamically linked `libstdc++.so` has not been tested.
- **For maximum safety on MIPS IV, add `-mno-lxc1-sxc1`.** See
  [Correctness traps](#correctness-traps). Its runtime cost with GCC 15 has not
  been measured.

The universal choice between `-mtune=r5000` and `-mtune=sb1` is not settled
yet. See [Open questions](#open-questions).

A Makefile fragment for the universal set:

```make
CC      = mips-sgi-irix6n32-gcc
AR      = mips-sgi-irix6n32-gcc-ar
RANLIB  = mips-sgi-irix6n32-gcc-ranlib
OPT     = -march=mips4 -mtune=r5000 -fno-schedule-insns \
          -O3 -funroll-loops -mno-shared -flto -ffp-contract=off
CFLAGS  = -std=gnu17 $(OPT)
LDFLAGS = $(OPT)
```

## Does this apply to SGI_Toolchain?

Yes. The O2 measurements used `SGI_GCC/irix-gcc-lto`, the toolchain that
SGI_Toolchain grew out of. It has the same GCC 15.2.0, the same binutils
2.23.2 and the same pdaxrom IRIX patches. This was checked on 2026-12-16:

- **Same instructions.** Kernels, whetstone, dhrystone, linpack and stream were
  each built with six flag sets: the baseline, the four recommended sets above,
  and `-march=mips4`. That is 30 builds per toolchain. The two toolchains
  produced the same instructions in every build.
  - The `.text` of 19 of the 30 executables is byte-identical.
  - In the other 11, only data addresses differ (immediate offsets and address
    constants in `.text`), by 4–16 bytes.
- **Why addresses differ.** SGI_Toolchain's `libgcc`/`crt` objects carry 4 more
  bytes of `.eh_frame`. Patch 12 records the return-address column for C++
  exceptions, so the data that follows moves slightly.
- **Run on IRIX.** The baseline and the mips3 recommendation, as built by
  SGI_Toolchain, were run on IRIX 6.5 (emulated Indy, R4400). All five programs
  gave the reference checksums of the O2 runs: kernels 732585280, dhrystone
  867289527, whetstone 1097166992, and linpack and stream `validate PASS`.
- **MIPS IV binaries could not run.** The emulator is an R4400, so the mips4
  builds from SGI_Toolchain have not been run.

A shift of a few bytes in data layout can move individual timings by a few per
cent. [Reading benchmark numbers](#reading-benchmark-numbers-on-irix) shows a
layout effect of this kind. This has not been measured for the SGI_Toolchain
builds.

**GCC 16.2** (the current SGI_Toolchain) was measured on the R10000 with the
universal set: geomean 1.057 against MIPSpro `-O3 -IPA`, against 1.048 for
GCC 15.2 and 1.044 for 15.3 (lame 31.0 s against MIPSpro's 35.7 s). Its IRIX
compatibility patches cost nothing; whetstone even gains 4 % because
`sin(x)*cos(x)` now calls libm's `__dcis` as MIPSpro does. Details:
[benchmark-results.md](benchmark-results.md#gcc-152-153-and-162-2026-12-16).

## The flags one by one

### `-march=mips4`: the biggest single gain on MIPS IV machines

MIPS IV adds `madd.d`/`msub.d` (multiply-add), `movn`/`movz` (conditional
moves) and the indexed FP loads and stores. Every O2, Octane and
R5000/R10000 Indigo2 has it.

- **R10000:** in round 1, lame took 35.2 s with MIPS III and 29.0–31.2 s with
  any MIPS IV variant, 12–18 % less. In the suite's matrix, `-march=mips4` cut lame by 15 %
  at `-O2` for GCC 15.
- **R5000:** linpack gains 31–34 % from `madd.d`, lame 4–5 %. MIPS III is the
  worst variant on both machines (linpack 23.8 MFLOPS on the R5000, against
  33.0).
- **Results stay bit-identical.** The R5000 and R10000 `madd` rounds the
  product before the add; it is not fused. GCC 15 knows this for every MIPS IV
  CPU except the R8000, and emits `madd.d` even under `-ffp-contract=off`. lame's
  MP3 stayed bit-identical in every variant of the tuning runs on both CPUs,
  except the `-Ofast` ones ([below](#flags-that-change-results)).

### `-mtune`: schedule for the right pipeline

- **`-march=mips4` alone tunes for the R10000.** It produces the same code as
  `-march=r10000`, except that `-march=r10000` also turns on `-mfix-r10000`, an
  erratum workaround for `ll`/`sc` loops.
- **Every `-mtune` value gives different code:** r4000/r4400, r4600, r5400,
  r5500, rm7000, r8000, rm9000, r10000–r16000, sb1, sr71000, octeon,
  loongson2f/3a, and others.

Measured with `-O3 -funroll-loops -mno-shared -flto` (geomean against the
baseline):

| Tuning | R5000 | R10000 | Notes |
| --- | --- | --- | --- |
| `-mtune=r5000` | **1.167** | 1.092 | best on the R5000; linpack 33.0 against 28.2 with R10000 tuning |
| `-mtune=r10000` (`-march=mips4` alone) | 1.138 | **1.114** | best dhrystone on the R10000 (298 VAX MIPS) |
| `-mtune=rm7000` | 1.135 | 1.101 | |
| `-mtune=sb1` | 1.115 | 1.096 | fastest lame on the R10000 (29.0 s), lowest geomean on the R5000 |

- **On the R5000, R5000 tuning is worth about 3 %** over R10000 tuning: lame
  55.1 s against 57.2 s.
- **On the R10000, R10000 tuning is worth about 2 %** over R5000 tuning: lame
  29.9 s against 31.0 s.
- **Do not tune for the R10000 while staying on MIPS III.** On the R5000,
  `-mtune=r10000` slowed the kernels (4.57 s against 4.38 s). On the R10000
  itself, with `-march=mips3 -mno-shared`, it lowered dhrystone from 300 to
  285 VAX MIPS. With `-march=mips4`, R10000 tuning is fine on the R10000
  (see the table above).

### `-fno-schedule-insns`: the R10000's linpack

This switch turns off the first instruction-scheduling pass, the one before
register allocation.

- **R10000:** it raises linpack by 5–22 %, depending on the tuning. With
  `-mtune=r5000` the gain is largest: 70.9 → 86.2–87.9 MFLOPS. Without the
  early pass, or with it limited by register pressure, the unrolled daxpy loop
  suits the out-of-order R10000 better. Other programs barely move.
- **R5000:** no effect. Geomeans stay within ±1 %, and linpack stays at 33.0.
- **`-fsched-pressure`** (pressure-aware early scheduling) does the same job on
  the R10000. It reached 1.120–1.126, close to `-fno-schedule-insns`.

This is why the universal set is "R5000 tuning plus `-fno-schedule-insns`": it
is the best R5000 variant (1.168) and also the best R10000 variant measured
(1.134).

### `-funroll-loops`: GCC does not unroll at `-O3`

GCC 15 leaves `-funroll-loops` (and `-fmodulo-sched`) off at `-O3`, which
`-Q --help=optimizers` confirms. MIPSpro does unroll at `-O3`, so the two
compilers' `-O3` are not the same request.

- **R5000:** +7 % geomean (1.096 → 1.171 without and with it, round 1).
  - The kernels gain the most. The first measurement, on the R5000 in
    2026-08, went from 5.53 to 4.38 s with this one flag, which put GCC ahead
    of MIPSpro `-O3` (4.84 s).
  - `branchy` gains as well (0.69 → 0.51 s).
- **R10000:** lame within ±1 % of `-O3`, kernels 4.35 → 3.51 s (`-O3`
  against `-O3 -funroll-loops`).
- **Call-heavy code can lose about 5 %.** Whetstone on the R10000 fell from
  299 to 283 MWIPS (`-O2` against `-O3 -funroll-loops`). The extra time was in
  module 8, the procedure calls.
- **Code size grows.** lame's text was 296 KB at `-O2`, 376 KB at `-O3` (+27 %)
  and 474 KB with unrolling (+60 %). The O2's L1 instruction cache is 32 KB.

### `-mno-shared`: direct calls in executables

By default, n32 code is position-independent: every call loads the target from
the GOT into `$t9`, and `$gp` is reset after it. `-mno-shared` keeps the IRIX
calling convention (`-mabicalls`) but generates non-PIC code, so calls go
straight to the function.

- **Calls get cheaper.** On the R10000, dhrystone went from 255 to 300 VAX
  MIPS (+18 %, which is 13 % above MIPSpro `-IPA`). Whetstone's procedure-call
  module fell from 1.15 to 1.01 s.
- **Shared libraries still work.** The binaries still link the shared `libc`,
  and every checksum stayed correct.
- **Only for code that ends up in an executable.** Objects built with
  `-mno-shared` cannot go into a shared library.

### `-flto`: whole-program optimisation

LTO needs the binutils 2.23.2 linker plugin, which this toolchain has. Before,
GCC only produced fat objects through `collect2` and never looked inside `.a`
archives.

- **Inlining across files** is where LTO pays. The kernels' `tiny/call` fell
  from 0.14 s to 0.04 s, as fast as MIPSpro `-IPA`. With the tuned flags,
  kernels went from 3.55 to 3.46 s and dhrystone from 285 to 296 on the
  R10000.
- **lame gets smaller:** its text fell from 375 997 to 328 652 bytes, because
  LTO also reaches into `libmp3lame.a`.
- **LTO on its own buys little.** `-O3 -flto` against `-O3` was within a few
  per cent on most programs. It is the combination with the flags above that
  counts.

### `-O2` against `-O3`

- **With `-funroll-loops`, `-O2` was close to `-O3`.** `-O2 -funroll-loops`
  scored 1.148 against 1.167 on the R5000, and 1.093 against 1.092 on the
  R10000.
- **On the R5000, `-O2` without unrolling** (`-march=r5000 -O2`) scored 1.087.
- **Whetstone-like code with many calls** was fastest at `-O2 -mno-shared` on
  the R10000 with mips3 (312 MWIPS, against 292 with
  `-O3 -funroll-loops -mno-shared`).

## Flags that did not help

All of these were measured on top of the tuned set, three rounds each:

| Flag | Effect |
| --- | --- |
| `-fprefetch-loop-arrays` | none (R5000 geomean 1.161 against 1.166–1.171) |
| `-fipa-pta` | none (1.162) |
| `-mno-check-zero-division` | none (1.169, within noise) |
| `-fno-trapping-math` | none (R5000 1.165; R10000 1.089 against 1.092) |
| `-fmodulo-sched -fmodulo-sched-allow-regmoves` | none; does not software-pipeline `dot` the way MIPSpro does |
| `-fno-math-errno` | none on these programs |
| `-floop-nest-optimize` (Graphite) | **harmful**: R5000 kernels −14 %, lame −3 %. It reports "loop nest optimized" but leaves `matmul` as it was. |
| `-mtune=r10000` with `-march=mips3` | harmful on both CPUs (see above) |

## Flags that change results

Each of these was faster, and each changed lame's MP3 output. They are not
safe for code that must give the same results as before.

| Flags | lame | Problem |
| --- | --- | --- |
| `-Ofast` (GCC) | 54.0 s against 55.2 s | Changes the MP3: FP reassociation, no IEEE semantics. |
| MIPSpro `-Ofast=ip32_5k` | 53.8–53.9 s | Changes the MP3. It implies `-OPT:alias=typed`. |
| MIPSpro `-OPT:alias=typed` | 54.8 s | lame breaks the typed-aliasing rules. |

- **Fast-math modes can make benchmark loops collapse.** Under MIPSpro
  `-Ofast`, reassociation makes the kernels' repeated `dot` loop collapse: it
  runs 10× faster (0.08 s). That is an artefact of the benchmark, not a
  speed-up.
- **`-ffp-contract=off` has no cost on the R5000 or R10000.** Their `madd`
  rounds like a separate multiply and add, so GCC emits it anyway, and
  `-ffp-contract=fast` gave byte-identical binaries for `-march=r5000`. Keep
  the flag, so that a fused-madd CPU (R8000) or a different compiler cannot
  change results silently.

## Profile-guided optimisation (PGO)

PGO made lame 1.7 % faster on the R5000 (55.19 → 54.27 s) when trained on a
different input, a synthetic 15 s clip. MIPSpro feedback (`-fb_create` and
`-fb_opt`) gave 3.0 % (56.09 → 54.41 s). With feedback, the two compilers end
level on lame.

- **dhrystone: +30 %**, because PGO inlines the hot procedures.
- **whetstone: +73 %, but this is an artefact.** After inlining, GCC sees that
  every iteration of module 8 computes the same value, and it hoists the work
  out of the loop.
- **Branch-heavy loops can lose.** In `branchy`, PGO replaced a conditional
  move with a branch, 0.51 → 0.69 s. The kernels lost 4 % overall.

How to do it with this toolchain (the procedure used on the O2):

1. **Build an instrumented binary.** Use the same flags plus
   `-fprofile-generate`, for both compiling and linking. libgcov is linked in
   statically, so nothing extra has to be installed on IRIX.
2. **Create the profile directories on IRIX first.** The `.gcda` files are
   written to the object file paths of the build host, placed under
   `GCOV_PREFIX`. IRIX's libgcov does not create directories, so create them
   yourself:

   ```sh
   # on IRIX, sh; /home/me/proj/src is where the objects were on the build host
   P=/usr/tmp/gcda
   mkdir -p $P/home/me/proj/src
   GCOV_PREFIX=$P GCOV_PREFIX_STRIP=0; export GCOV_PREFIX GCOV_PREFIX_STRIP
   ./app <training input>
   (cd $P && tar cf ../gcda.tar .)
   ```

3. **Rebuild with the profile.** Copy the `.gcda` files back next to the
   objects on the build host. Then rebuild with
   `-fprofile-use -fprofile-correction -Wno-missing-profile`.
   - Keep the `.gcda` files across `make clean`. The O2 scripts saved them in a
     tar before cleaning.

Expect a few per cent on real code. Check branch-heavy inner loops, which can
lose.

## Correctness traps

### Indexed FP loads on MIPS IV (`lwxc1`): use `-mno-lxc1-sxc1` to be safe

GCC's MIPS backend assumes that an address built with 32-bit wrapping
arithmetic (`addu`) can also be used as base plus index in
`lwxc1`/`ldxc1`/`swxc1`/`sdxc1`. Those instructions add the two in 64 bits and
do not wrap. Under n32, the stack lies just below `0x80000000`. If GCC splits
an address into two halves that both have bit 31 set, the 32-bit sum is
correct but the 64-bit sum is not a valid user address. The program then dies
with SIGBUS (AdEL).

- **GCC 9.2 crashes because of it.** Its MIPS IV lame builds (the suite's
  `-O3` and LTO builds, and all three tuned builds) die with SIGBUS on both
  O2s. In the tuned builds the fault is in `L3psycho_anal_vbr`, at
  `lwxc1 $f2,t3(s5)`.
- **GCC 15.2 has the same code** (`mips.md`, byte-for-byte identical). In
  lame, GCC 15 uses a stack or frame register as an operand of an indexed FP
  access 17–18 times (73 times in the LTO build), against 5–7 times for
  GCC 9.2. All GCC 15 MIPS IV builds ran correctly, but that only shows they did
  not hit an overflowing pair on that input.
- **This is GCC bug PR target/78176**, open since 2016. The only fix ever
  committed is the switch `-mno-lxc1-sxc1`, which stops GCC from emitting
  these four instructions. The binary stays MIPS IV (`madd`, `movn`/`movz`
  remain).
- **In SGI_Toolchain builds with the universal flags,** linpack contains 43 of
  these instructions and whetstone 2. `-mno-lxc1-sxc1` removes all of them for
  80 bytes of text.
- **The cost is unknown for GCC 15.** With GCC 9.2 on the R10000, the switch
  cost about 8 % on linpack with R5000 tuning.

MIPS III code (`-march=mips3`) cannot contain these instructions and is not
affected. This toolchain is configured with the upstream default, so the
instructions are enabled unless you pass the switch.

### C dialect: do not use the GCC 15 default (`gnu23`) or strict ISO modes

- **GCC 15 compiles C as `gnu23` by default.** In C23 `bool` is a keyword, and
  the sysroot's `curses.h:58` (`typedef char bool;`) is then a hard error. Use
  `-std=gnu17` (or `gnu99`). This was checked with SGI_Toolchain.
- **`-std=c99` and `-std=c89` are strict ISO.** They define `__STRICT_ANSI__`,
  and the IRIX headers then hide POSIX: `strdup` becomes an implicit
  declaration. Use `-std=gnu99` or `-std=gnu89`.
  - MIPSpro's `-c99` keeps the POSIX namespace, so `-std=gnu99` is its GCC
    counterpart.
- **For the C99 math functions** (`round`, `trunc`, …) GCC 15.2 needed
  `-D__c99`; SGI_Toolchain 16.2 defines `__c99` itself for `-std=c99` and
  later and for C++, as MIPSpro's `-c99` does. See the
  [README](../README.md#notes-on-the-target).

### GCC 9.2 is not an alternative

GCC 9.2 (the SGUG-RSE cross compiler) was built with the three best flag sets
and compared on the R10000.

- **It miscompiles lame at MIPS IV.** This is the `lwxc1` defect above.
- **With `-mno-lxc1-sxc1` it is still slower:** 4–5 % on the geomean, lame
  4–9 %, whetstone 17–19 %.
- **Its trig code is slow.** GCC 9.2 merges `sin(x)`/`cos(x)` into one call
  of IRIX's slow `cexp`, because IRIX has no `sincos`. Whetstone's trig module
  takes 1.43 s against 0.59 s with GCC 15 (two calls) and 0.52 s with
  SGI_Toolchain's GCC 16.2 (libm's `__dcis`, MIPSpro 0.48 s).

## Where GCC still loses to MIPSpro

Tuned, both compilers are level on lame. On the R5000, GCC took 55.2 s and
MIPSpro 55.9 s. Both were 14–15 % faster than the suite builds.

- **GCC wins dhrystone:** 265 against 209 VAX MIPS.
- **MIPSpro wins dense loop nests.** Its `matmul` is 2× faster (0.26 against
  0.61 s on the R5000): about 2.5 cycles per multiply-add, against about 5.8
  for GCC.
  - **What MIPSpro does.** Its loop-nest optimiser expands the accumulator
    into `c[i][j]`, which makes the nest perfect. It then tiles j by 24 and k
    by 30, so that the part of `b` in use stays in L1. Finally it unrolls and
    jams i and j 4×4, which gives 16 independent accumulators.
  - **What GCC does.** It keeps one serial chain of eight `madd.d` per
    iteration. Its interchange and unroll-and-jam give up, because the nest is
    not perfect.
  - **Modern compilers do not do this either:** not GCC 15 with Graphite, not
    clang 18. For dense linear algebra on IRIX, use a library such as
    `complib.sgimath`.
- **MIPSpro software-pipelines `dot`:** 0.68 s against 0.75 s on the R10000.
  `-fmodulo-sched` does not close this gap.
- **MIPSpro wins whetstone:** 160 against 151 MWIPS on the R5000, 316 against
  about 290–300 on the R10000.

## Reading benchmark numbers on IRIX

- **The emulator does not predict hardware.** On `iris`, MIPSpro `-O3` and
  `-IPA` lame were slower than `-O2`; on the real R10000 they were faster. The
  emulator's cost is dominated by the memory path, so it under-rewards what
  optimisers buy. One example: MIPSpro `-IPA` sped up `dot` 4.8× on the
  emulator and 14.6× on hardware. Use the emulator to find bugs, not for
  timing.
- **Wall time varies by up to 5 % between runs; CPU time stays within 0.7 %.**
  Compare user CPU time (`timex`), and treat wall-time differences below 5 %
  as noise.
- **Code layout alone can cost a lot.** The suite's GCC 15 `-O3 -march=mips4`
  whetstone ran at 220 MWIPS. An LTO build with the same instructions for the
  hot functions, at different addresses, ran at 280. The cause inside the
  R10000 was not found.
- **Benchmarks that let the compiler delete work measure the deletion.** The
  first O2 run ranked compilers by how much of Whetstone and Dhrystone they
  optimised away. The suite now observes every result and calls procedures
  through volatile pointers. Apply the same care to your own benchmarks.
- **The R5000 and R10000 respond differently.** Unrolling helps the in-order
  R5000 much more, MIPS IV helps the R10000 much more, and the best tuning
  differs. Measure on the machine you care about.

## Open questions

- **The universal tuning is not decided.** The candidates are `-mtune=r5000`
  and `-mtune=sb1`, both with `-fno-schedule-insns`. On the R10000 they are
  level (1.134 against 1.132), and sb1 gives the faster lame (28.30 against
  30.76 s). Round 2 on the R5000 has not run yet. In round 1, sb1 without
  `-fno-schedule-insns` was the worst tuning on the R5000 (1.115).
- **The runtime cost of `-mno-lxc1-sxc1` with GCC 15** has not been measured
  on either CPU.
- **R4000/R4400 hardware** (Indy, Indigo2) has never been measured, and no
  MIPS III tuning (`-mtune=r4400`, `-mtune=r4600`) has been compared.
- **C++** has not been measured with these flags.
