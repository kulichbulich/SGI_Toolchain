# Benchmark results behind the flag recommendations

This document holds the measured data behind
[compiler-tuning.md](compiler-tuning.md): machines, method, every flag-tuning
round, and where the raw data lives. The numbers are copied from the
write-ups of the measurement runs (see [Sources](#sources)); nothing here was
re-measured, except the SGI_Toolchain code comparison in
[compiler-tuning.md](compiler-tuning.md#does-this-apply-to-sgi_toolchain).

All GCC numbers come from GCC 15.2.0 + binutils 2.23.2 (`SGI_GCC/irix-gcc-lto`,
the predecessor of this toolchain, which generates the same instructions),
unless a row says GCC 9.2 or clang.

## Contents

- [Machines](#machines)
- [Programs and correctness checks](#programs-and-correctness-checks)
- [Method](#method)
- [The suite on the R10000 (2026-12-11 to 12-13)](#the-suite-on-the-r10000-2026-12-11-to-12-13)
- [Flag tuning on the R10000, MIPS III (2026-12-13)](#flag-tuning-on-the-r10000-mips-iii-2026-12-13)
- [Flag tuning on the R5000 (2026-12-14)](#flag-tuning-on-the-r5000-2026-12-14)
- [One flag set for both CPUs (2026-12-14)](#one-flag-set-for-both-cpus-2026-12-14)
- [GCC 9.2 against GCC 15.2 (2026-12-14)](#gcc-92-against-gcc-152-2026-12-14)
- [GCC 15.2, 15.3 and 16.2 (2026-12-16)](#gcc-152-153-and-162-2026-12-16)
- [GCC 16.2 on real programs: SGUG-RSE packages, Chocolate Doom and C++ (2026-12-17/18)](#gcc-162-on-real-programs-sgug-rse-packages-chocolate-doom-and-c-2026-121718)
- [LTO partitions and the R5000's micro-TLB (2026-12-18/19)](#lto-partitions-and-the-r5000s-micro-tlb-2026-12-1819)
- [R5000 against R10000, same binaries](#r5000-against-r10000-same-binaries)
- [Why MIPSpro's matmul is 2× faster](#why-mipspros-matmul-is-2-faster)
- [Sources](#sources)

## Machines

| | R10000 O2 (`o2r10k`) | R5000 O2 (`o2r5k`) |
| --- | --- | --- |
| CPU | R10000 rev 2.7, 195 MHz, R10010 FPU | R5000 rev 2.1, 200 MHz |
| caches | 32 + 32 KB L1, 1 MB L2 | 32 + 32 KB L1, 1 MB L2 |
| RAM | 256 MB | 256 MB |
| OS | IRIX 6.5.22m | IRIX 6.5.22m (a clone of the R10000's disk) |
| disk | BlueSCSI v2, sync Fast-10 | BlueSCSI v2 |

- Both machines share the O2's memory system: main-memory bandwidth is the
  same on both (stream triad ~70–80 MB/s).
- The R10000 is out-of-order with two FP units; the R5000 is in-order with one.
- The first R5000 numbers (runner id `kulich-o2`, kernels 2026-08, lame
  2026-09) came from an R5000 rev 2.1 / 200 MHz O2 as well; the 2026-12 R5000
  runs reproduce them within 1–5 %.
- o2r5k's `/etc/compiler.defaults` is `-DEFAULT:abi=n32:isa=mips4:proc=r10k`
  (inherited from the R10000 clone), so MIPSpro there schedules for the R10000
  unless given `-r5000`.

## Programs and correctness checks

| Program | Argument | Metric | Check |
| --- | --- | --- | --- |
| lame 4.0 | `workload-100.raw` (56.7 s of audio) | wall seconds, lower is better | MP3 bit-identical: `cksum` 2340325243 (suite md5 `c1bbb4e2371d3be834aeb1b67aec2d85`) |
| kernels | 20 (SCALE) | CPU seconds, sum of 9 kernels | checksum-int 732585280 |
| dhrystone 2.1 | 1 000 000 loops | VAX MIPS | checksum-int 867289527, `validate PASS` |
| whetstone | 10 000 loops | MWIPS (suite units) | checksum-int 1097166992, `validate PASS` |
| linpack | 200 (n = 100, double) | MFLOPS | solution mean 1.000000, `validate PASS` |
| stream | 10 passes, 2 000 000 doubles | triad MB/s | array sums 3.000000, `validate PASS` |

- lame's options: `-r -s 44.1 --bitwidth 16 --signed --little-endian -t
  --noreplaygain --silent -m j -b 128 -q 3`.
- The nine kernels (`codegen/` in SGI_Benchmark) each isolate one optimisation:
  `dot` (serial FP sum), `reduce`, `matmul` (64³), `branchy`, `stride`,
  `switch` (indirect jump per element), `bits`, `dead`, `tiny/call` (a
  4-instruction leaf in another file).
- dhrystone and whetstone were rewritten so that no compiler can delete timed
  work (SGI_Benchmark PORTING.md bugs 60–62): every result is observed, starting
  values are `volatile`, and procedures are called through volatile pointers.
  Rows from before 2026-12-12 are not comparable with later ones.
- The suite's whetstone counts its own loop units; compare its MWIPS only with
  each other, not with published Whetstone results.

## Method

- **Builds.** GCC variants were cross-built on the PC; MIPSpro 7.4.4m variants
  were built natively on the O2. All GCC rows use `-mabi=n32 -std=gnu99
  -ffp-contract=off` unless they say `-Ofast`. GCC lame binaries were linked
  `-static`, MIPSpro lame binaries dynamically.
- **Runs.** Three rounds, every binary once per round, median reported. Every
  run's checksum and `validate` were checked; a variant that changed lame's MP3
  is marked "differs" and excluded from recommendations.
- **Geomean.** For each program, speed relative to the reference binary on the
  same machine (time ratio for lame and kernels, rate ratio for the others);
  geomean = geometric mean over the six programs. The reference `g.base` is the
  suite's GCC 15 LTO build: `-march=mips3 -O3 -flto -ffp-contract=off`.
- **Noise.** Wall times (lame) vary up to 5 % between boots while user CPU time
  stays within 0.7 %; the other programs use CPU time. IRIX's `clock()` steps
  by 10 ms. Repeated variants agreed within 1–2 % across rounds.
- **The suite's optimisation levels** (`vocab/gcc.mk`): `O2` = `-O2`, `O3` =
  `-O3`, `OMAX` = `-O3 -funroll-loops` (GCC) / `-O3 -fomit-frame-pointer`
  (clang) / `-O3 -IPA -OPT:Olimit=0` (MIPSpro), `OLTO` = `-O3 -flto` (GCC) /
  `-O3 -IPA` (MIPSpro). `-isa-mips4` cells add `-march=mips4`.
- **MIPSpro strict-IEEE set** (used in every MIPSpro row so that it computes the
  same bits as GCC): `-OPT:IEEE_arithmetic=1:roundoff=0
  -OPT:fast_exp=OFF:fast_complex=OFF
  -OPT:IEEE_NaN_inf=ON:fold_reassociate=OFF:recip=OFF:rsqrt=OFF:div_split=OFF`,
  with `-n32 -c99`.

## The suite on the R10000 (2026-12-11 to 12-13)

All 168 cross-built cells and 30 MIPSpro native cells; 196 of 198 OK in the
first run, 132 of 132 in the re-run with the fixed dhrystone/whetstone. The two
failures are GCC 9.2 `-isa-mips4` lame at O3 and OLTO (SIGBUS, the `lwxc1`
defect), on both O2s.

**lame**, median wall seconds; in brackets the speed-up against the R5000 O2
(`kulich-o2`, 2026-09) for the same binary:

| level | gcc 9.2 | gcc 15 | gcc 15 LTO | clang 18 | MIPSpro 7.4.4m |
| --- | --- | --- | --- | --- | --- |
| O2 | 36.99 (1.74×) | 37.82 (1.70×) | 36.79 (1.74×) | 35.04 | 36.51 |
| O3 | 35.68 (1.75×) | 36.15 (1.76×) | 36.26 (1.77×) | 34.94 | 35.42 |
| O2 mips4 | 34.00 (1.84×) | 32.06 (1.94×) | 32.55 (1.92×) | 32.09 | – |
| O3 mips4 | SIGBUS | 32.08 (1.89×) | 32.07 (1.89×) | 32.01 | – |
| OLTO | 36.14 (1.77×) | – | 36.68 (1.72×) | – | 34.96 |
| OLTO mips4 | SIGBUS | – | **31.98** (1.91×) | – | – |
| OMAX | 35.33 (1.69×) | 36.42 (1.63×) | 36.41 (1.63×) | 34.73 | 34.35 |
| O0 | 104.13 (1.84×) | 104.11 (1.85×) | 104.60 (1.83×) | 103.83 (1.87×) | 116.89 |

- mips4 against mips3 at O2: R10000 −8 to −15 %, R5000 −2 to −3 %.
- OMAX against O3: R10000 −1 to +1 %, R5000 −4 to −8 %.
- By user CPU time at O2, clang and MIPSpro (33.4–33.7 s) are about 4 % faster
  than the three GCC builds (34.7–35.3 s); the wall-time gaps are partly noise.

**kernels**, `codegen/run-bench.sh`, SCALE=20, best of 3, seconds (all 17
variants give checksum 732585280):

| variant | R5000 | R10000 | speed-up |
| --- | --- | --- | --- |
| gcc15 -O0 | 22.44 | 14.84 | 1.51× |
| gcc15 -O1 | 6.30 | 4.56 | 1.38× |
| gcc15 -O2 | 5.54 | 4.42 | 1.25× |
| gcc15 -O3 | 5.54 | 4.35 | 1.27× |
| gcc15 -O2 -funroll-loops | 4.39 | 3.52 | 1.25× |
| gcc15 -O3 -funroll-loops | 4.38 | 3.51 | 1.25× |
| gcc15 -O3 -funroll-loops -mtune=r10000 | 4.57 | 3.50 | 1.31× |
| MIPSpro -O0 | 20.89 | 15.05 | 1.39× |
| MIPSpro -O1 | 16.60 | 12.44 | 1.33× |
| MIPSpro -O2 | 5.33 | 3.83 | 1.39× |
| MIPSpro -O3 | 4.84 | 3.41 | 1.42× |
| MIPSpro -O3 -IPA | 3.48 | 2.55 | 1.36× |

MIPSpro time / GCC time at the same level: O2 0.96 (R5000) and 0.87 (R10000);
O3 0.87 and 0.78. GCC `-O3 -funroll-loops` (3.51 s) almost catches MIPSpro
`-O3` (3.41 s) on the R10000.

**dhrystone** (VAX MIPS) and **whetstone** (MWIPS), fixed suite:

| level | gcc 9.2 | gcc 15 | gcc 15 LTO | clang | MIPSpro |
| --- | --- | --- | --- | --- | --- |
| dhrystone O2 | 253 | 259 | 260 | 172 | 251 |
| dhrystone OMAX | 258 | 260 | 261 | 229 | 262 |
| dhrystone OLTO | 267 | – | 254 | – | 262 |
| whetstone O2 | 231 | 297 | 298 | 269 | 286 |
| whetstone O2 mips4 | 235 | 301 | 301 | 271 | – |
| whetstone O3 mips4 | 237 | 220 ¹ | 280 | 270 | – |
| whetstone OLTO | 227 | – | 283 | – | **316** |

¹ Layout outlier: the hot functions have the same instructions as the LTO
build's (280), only at different addresses; all of the loss is in module 8
(2.30 s against 1.15–1.33 s).

clang keeps a frame pointer in every function on this target
(`-mframe-pointer=all`); that costs it on every call (kernels' `tiny/call` 2.7×
slower, dhrystone 172 against ~260). With `-fomit-frame-pointer` (its OMAX) it
reaches 229.

## Flag tuning on the R10000, MIPS III (2026-12-13)

The first tuning round asked how close GCC and clang get to MIPSpro. 19
variants of kernels, whetstone and dhrystone, all `-march=mips3`, three rounds,
median:

| variant | flags (besides `-ffp-contract=off`) | kernels s | whetstone MWIPS | dhrystone VAX MIPS |
| --- | --- | --- | --- | --- |
| gcc 15 O2 (suite) | `-O2` | 4.44 | 299 | 255 |
| gcc 15 | `-O2 -mno-shared` | 4.37 | **312** | **300** |
| gcc 15 OMAX (suite) | `-O3 -funroll-loops` | 3.52 | 283 | 255 |
| gcc 15 | `-O3 -funroll-loops -mno-shared` | 3.52 | 292 | **300** |
| gcc 15 | … `-mno-shared -mtune=r10000` | 3.55 | 294 | 285 |
| gcc 15 | … + `-floop-nest-optimize` | 3.55 | 306 | 292 |
| gcc 15 | … + `-fmodulo-sched -fmodulo-sched-allow-regmoves` | 3.55 | 294 | 285 |
| gcc 15 | … + `-fno-math-errno` | 3.55 | 294 | 285 |
| gcc 15 LTO OLTO (suite) | `-O3 -flto` | 4.35 | 283 | 254 |
| gcc 15 LTO | `-O3 -funroll-loops -mno-shared -mtune=r10000 -flto` | **3.46** | 294 | 296 |
| clang O2 (suite) | `-O2` | 4.69 | 265 | 166 |
| clang OMAX (suite) | `-O3 -fomit-frame-pointer` | 4.41 | 297 | 228 |
| clang | … + `-funroll-loops` | 4.42 | 297 | 228 |
| clang | `-fno-pic` (3 variants) | crash | crash | crash |
| MIPSpro O2 | `-O2` | 3.84 | 287 | 247 |
| MIPSpro O3 | `-O3` | 3.40 | 281 | 262 |
| MIPSpro OLTO | `-O3 -IPA` | **3.29** | **316** | **266** |

Per kernel, seconds (median of 3):

| variant | total | dot | reduce | matmul | branchy | stride | switch | bits | tiny/call |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| gcc `-O2` | 4.44 | 1.23 | 0.17 | 0.38 | 0.57 | 0.04 | 1.30 | 0.59 | 0.16 |
| gcc `-O3 -funroll-loops` | 3.52 | 0.75 | 0.09 | 0.29 | 0.41 | 0.03 | 1.30 | 0.53 | 0.12 |
| gcc LTO tuned | 3.46 | 0.78 | 0.09 | 0.29 | 0.41 | 0.03 | 1.30 | 0.52 | 0.04 |
| clang `-O2` | 4.69 | 1.26 | 0.00 | 0.40 | 0.70 | 0.05 | 1.27 | 0.60 | 0.41 |
| clang OMAX | 4.41 | 1.20 | 0.00 | 0.47 | 0.68 | 0.04 | 1.28 | 0.60 | 0.14 |
| MIPSpro `-O3` | 3.40 | 0.68 | 0.13 | 0.14 | 0.46 | 0.04 | 1.29 | 0.52 | 0.14 |
| MIPSpro `-O3 -IPA` | 3.29 | 0.68 | 0.13 | 0.15 | 0.46 | 0.02 | 1.29 | 0.52 | 0.04 |

Whetstone module 8 (procedure calls), seconds: gcc `-O2` 1.15, gcc
`-O2 -mno-shared` 1.01, gcc `-O3 -funroll-loops` 1.27, clang `-O2` 1.51,
MIPSpro `-O3 -IPA` 1.01.

- clang's `reduce` 0.00 s: it replaces the loop with the closed formula of the
  arithmetic series.
- clang's `-fno-pic` binaries die with SIGSEGV before printing; not
  investigated.
- The recommendation of this round (`-O3 -funroll-loops -mno-shared`, MIPS III)
  is superseded by the MIPS IV rounds below, which are 12–18 % faster on lame.

## Flag tuning on the R5000 (2026-12-14)

Six programs per variant. Round 1: 14 variants; round 2: 10 (PGO and extra
flags); round 3: MIPSpro feedback redone. Speed relative to `g.base` (higher is
better), lame in wall seconds. Round-2 numbers where a variant ran in both
rounds (they agree within 1–2 %).

| variant | lame s | kern | dhry | whet | linp | strm | geomean | MP3 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| gcc 15 LTO suite (`-mips3 -O3 -flto`) | 63.4 | 1.00 | 1.00 | 1.00 | 1.00 | 1.00 | 1.000 | ok |
| **gcc `-march=r5000 -O3 -funroll-loops -mno-shared -flto`** | **55.2** | 1.27 | 1.08 | 1.07 | 1.31 | 1.14 | **1.166** | ok |
| … same, `-march=mips3` | 57.6 | 1.27 | 1.07 | 1.04 | 0.98 | 1.14 | 1.098 | ok |
| … same, `-mtune=r5000` on mips3 | 59.1 | 1.31 | 1.08 | 1.05 | 1.01 | 1.14 | 1.106 | ok |
| … without `-funroll-loops` | 59.9 | 1.18 | 1.08 | 1.05 | 1.19 | 1.03 | 1.096 | ok |
| … `-O2` (no unrolling) | 60.0 | 1.11 | 1.08 | 1.06 | 1.19 | 1.03 | 1.087 | ok |
| … + `-fprefetch-loop-arrays` | 56.1 | 1.27 | 1.08 | 1.07 | 1.32 | 1.12 | 1.161 | ok |
| … + `-mno-check-zero-division` | 55.0 | 1.27 | 1.08 | 1.07 | 1.32 | 1.14 | 1.169 | ok |
| … + `-fipa-pta` | 55.5 | 1.28 | 1.08 | 1.07 | 1.28 | 1.14 | 1.162 | ok |
| … + `-floop-nest-optimize` (Graphite) | 57.1 | 1.04 | 1.08 | 1.07 | 1.36 | 1.16 | 1.131 | ok |
| … + PGO (`-fprofile-use`) | **54.3** | 1.22 | 1.41 | 1.86 ² | 1.18 | 1.16 | 1.310 ² | ok |
| … `-Ofast` | 54.0 | 1.27 | 1.08 | 1.14 | 1.48 | 1.16 | 1.211 | **differs** |
| MIPSpro suite (`-mips3 -O3 -IPA`, strict IEEE) | 66.0 | 1.18 | 0.84 | 1.05 | 1.09 | 1.10 | 1.033 | ok |
| MIPSpro `-mips4 -r5000 -O3 -IPA`, strict IEEE, madd off | 57.0 | 1.23 | 0.85 | 1.09 | 1.08 | 1.07 | 1.064 | ok |
| **MIPSpro … + `-TARG:madd=ON`** | **55.9** | 1.30 | 0.85 | 1.14 | 1.31 | 1.05 | **1.119** | ok |
| … + feedback (`-fb_create`/`-fb_opt`) ³ | **54.4** | 1.30 | 0.87 | 1.14 | 1.34 | 1.10 | 1.140 | ok |
| … + `-INLINE:aggressive=ON -OPT:unroll_times_max=8` | 57.3 | 1.30 | 0.85 | 1.14 | 1.33 | 1.12 | 1.129 | ok |
| … + `-OPT:alias=typed` | 54.8 | 1.30 | 0.86 | 1.14 | 1.28 | 1.08 | 1.125 | **differs** |
| MIPSpro `-Ofast=ip32_5k` + strict IEEE + madd | 53.8 | 1.22 | 0.86 | 1.14 | 1.35 | 1.08 | 1.127 | **differs** |
| MIPSpro `-Ofast=ip32_5k` | 53.9 | 1.69 ⁴ | 0.86 | 1.20 | 1.35 | 1.10 | 1.204 ⁴ | **differs** |

² Artefact: with PGO, whetstone module 8 (procedure P3) falls from 3.06 to
0.12 s because the loop-invariant body is hoisted after inlining.
³ Round 3. MIPSpro 7.4.4m silently ignores `-fb_opt <dir>` (the form cc(1)
describes); only `-fb_opt <dir>/<exe>`, the same prefix as
`-fb_create <dir>/<exe>`, works. Check that the final binary differs from the
non-feedback one.
⁴ Artefact: FP reassociation collapses the benchmark's repeated `dot` loop
(0.08 s, 10× faster).

Round 2 in absolute numbers (median of 3):

| variant | lame s | kern s | dhry | whet | linp | strm | geomean |
| --- | --- | --- | --- | --- | --- | --- | --- |
| g.base | 63.42 | 5.38 | 245.3 | 140.6 | 25.3 | 72.7 | 1.000 |
| g.r5 (`-march=r5000 -O3 -funroll-loops -mno-shared -flto`) | 55.19 | 4.24 | 264.7 | 150.6 | 33.0 | 82.8 | 1.166 |
| g.r5 + `-mno-check-zero-division` | 55.01 | 4.22 | 264.7 | 150.6 | 33.3 | 82.8 | 1.169 |
| g.r5 + `-fipa-pta` | 55.46 | 4.21 | 264.7 | 150.6 | 32.3 | 82.8 | 1.162 |
| g.r5 + Graphite | 57.11 | 5.18 | 264.7 | 150.4 | 34.3 | 84.2 | 1.131 |
| g.r5 + PGO | **54.27** | 4.42 | 344.9 | 261.1 ² | 29.7 | 84.2 | 1.310 ² |
| MIPSpro suite | 66.04 | 4.55 | 207.0 | 148.1 | 27.6 | 80.0 | 1.033 |
| MIPSpro `-mips4 -r5000 -O3 -IPA -TARG:madd=ON` | 55.94 | 4.13 | 209.2 | 160.0 | 33.0 | 76.2 | 1.119 |
| … + `-INLINE:aggressive=ON -OPT:unroll_times_max=8` | 57.34 | 4.13 | 208.5 | 160.0 | 33.6 | 81.4 | 1.129 |

Per kernel, round 1, seconds:

| variant | dot | reduce | matmul | branchy | stride | switch | bits | tiny/call |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| g.base (`-mips3 -O3 -flto`) | 1.17 | 0.22 | 1.08 | 0.66 | 0.07 | 1.25 | 0.84 | 0.08 |
| g.r5 | 0.83 | 0.26 | 0.59 | 0.51 | 0.08 | 1.18 | 0.71 | 0.06 |
| g.r5 without unrolling | 0.78 | 0.32 | 0.65 | 0.65 | 0.08 | 1.18 | 0.84 | 0.08 |
| g.r5 at `-O2` | 1.15 | 0.22 | 0.70 | 0.56 | 0.07 | 1.28 | 0.74 | 0.08 |
| MIPSpro suite | 0.87 | 0.33 | 0.36 | 0.76 | 0.05 | 1.33 | 0.84 | 0.06 |
| MIPSpro `-r5000 -TARG:madd=ON` | 0.82 | 0.34 | 0.27 | 0.58 | 0.05 | 1.26 | 0.76 | 0.06 |

Binary sizes (bytes): GCC lame (static) 361 622 for g.base, 431 285 for g.r5,
343 461 without unrolling, 302 709 with PGO, 281 861 at `-O2`. MIPSpro lame
(dynamic) 617 768 for the tuned build.

Recommended MIPSpro 7.4.4m flags for the R5000, for comparison:
`-n32 -mips4 -r5000 -O3 -IPA -TARG:madd=ON` plus the strict-IEEE set, linked
with `-n32 -mips4`; feedback adds 2–3 % on lame. Do not use
`-OPT:alias=typed` or `-Ofast` for lame-like code.

## One flag set for both CPUs (2026-12-14)

Every MIPS IV binary runs on both the R5000 and the R10000; the R5000 O2 runs
IRIX's 32-bit kernel, so the binaries stay n32. The variants differ only in
scheduling. All use `-mabi=n32 -mno-shared -flto -ffp-contract=off` and
`-O3 -funroll-loops` unless noted:

| variant | flags |
| --- | --- |
| g.base | suite: `-march=mips3 -O3 -flto` (reference) |
| u.m3 | `-march=mips3` |
| u.t5 | `-march=mips4 -mtune=r5000` (= `-march=r5000`, byte-identical) |
| u.t10 | `-march=mips4` (tunes for the R10000) |
| u.t7 | `-march=mips4 -mtune=rm7000` |
| u.sb1 | `-march=mips4 -mtune=sb1` |
| u.t5O2 | `-march=mips4 -mtune=r5000 -O2 -funroll-loops` |
| u.t5sp | u.t5 + `-fsched-pressure` |
| u.t5ns | u.t5 + `-fno-schedule-insns` |
| u.t5ntm | u.t5 + `-fno-trapping-math` |
| u.t10ns, u.sb1ns, u.t7ns | the tuning + `-fno-schedule-insns` (round 2) |
| u.t10sp | u.t10 + `-fsched-pressure` (round 2) |
| m.r5m | MIPSpro `-n32 -mips4 -c99 -r5000 -O3 -IPA -TARG:madd=ON` + strict IEEE |

**R5000, round 1** (198 runs, all checks OK, MP3 bit-identical everywhere):

| variant | lame s | kern s | dhry | whet | linp | strm | geomean |
| --- | --- | --- | --- | --- | --- | --- | --- |
| g.base | 63.08 | 5.44 | 245.3 | 140.6 | 25.0 | 73.8 | 1.000 |
| u.m3 | 57.96 | 4.27 | 263.5 | 146.4 | 23.8 | 82.8 | 1.087 |
| **u.t5** | 55.12 | 4.29 | 264.7 | 150.6 | 33.0 | 84.2 | **1.167** |
| u.t10 | 57.16 | 4.10 | 263.5 | 150.6 | 28.2 | 84.2 | 1.138 |
| u.t7 | 55.45 | 4.47 | 263.5 | 151.3 | 29.3 | 84.2 | 1.135 |
| u.sb1 | 57.35 | 4.44 | 255.2 | 151.1 | 27.5 | 85.7 | 1.115 |
| u.t5O2 | 54.70 | 4.22 | 264.7 | 150.4 | 29.3 | 84.2 | 1.148 |
| u.t5sp | 57.20 | 4.23 | 264.7 | 150.2 | 33.0 | 84.2 | 1.162 |
| **u.t5ns** | 55.97 | 4.21 | 264.7 | 150.6 | 33.0 | 84.2 | **1.168** |
| u.t5ntm | 55.72 | 4.51 | 264.7 | 150.4 | 35.4 | 82.8 | 1.165 |
| m.r5m (MIPSpro) | 56.02 | 4.14 | 209.2 | 160.0 | 32.3 | 80.0 | 1.124 |

**R10000, round 1** (198 runs, all checks OK, same MP3 as on the R5000):

| variant | lame s | kern s | dhry | whet | linp | strm | geomean |
| --- | --- | --- | --- | --- | --- | --- | --- |
| g.base | 35.90 | 4.33 | 253.0 | 282.5 | 78.5 | 73.8 | 1.000 |
| u.m3 | 35.24 | 3.42 | 298.0 | 290.7 | 70.3 | 81.4 | 1.075 |
| u.t5 | 31.02 | 3.45 | 290.4 | 288.2 | 70.9 | 81.4 | 1.092 |
| u.t10 | 29.87 | 3.45 | 298.0 | 293.3 | 75.1 | 80.0 | 1.114 |
| u.t7 | 30.56 | 3.39 | 290.4 | 294.1 | 73.2 | 78.7 | 1.101 |
| u.sb1 | **28.98** | 3.52 | 283.2 | 295.9 | 69.2 | 81.4 | 1.096 |
| u.t5O2 | 30.95 | 3.46 | 290.4 | 292.4 | 71.5 | 80.0 | 1.093 |
| u.t5sp | 31.03 | 3.53 | 287.4 | 289.0 | 85.3 | 81.4 | 1.120 |
| **u.t5ns** | 30.90 | 3.46 | 293.4 | 289.0 | **87.9** | 81.4 | **1.134** |
| u.t5ntm | 31.16 | 3.46 | 290.4 | 286.5 | 72.0 | 80.0 | 1.089 |
| m.r5m (MIPSpro, R5000 flags) | 35.54 | 3.68 | 267.2 | **316.5** | 79.2 | 77.4 | 1.068 |

m.r5m is scheduled for the R5000, so it is not a fair R10000 MIPSpro number
(its `dot` takes 1.25 s against 0.68 s with R10000 scheduling).

**R10000, round 2** (144 runs, all checks OK; the references reproduce
round 1):

| variant | lame s | kern s | dhry | whet | linp | strm | geomean |
| --- | --- | --- | --- | --- | --- | --- | --- |
| g.base | 36.06 | 4.33 | 253.0 | 282.5 | 77.8 | 73.8 | 1.000 |
| **u.t5ns** | 30.76 | 3.46 | 293.4 | 289.0 | **86.2** | 81.4 | **1.134** |
| **u.sb1ns** | **28.30** | 3.61 | 291.9 | **297.6** | 79.9 | 81.4 | **1.132** |
| u.t10ns | 30.16 | 3.53 | 296.4 | 294.1 | 80.6 | 81.4 | 1.127 |
| u.t10sp | 30.26 | 3.46 | 296.4 | 294.1 | 80.6 | 80.0 | 1.126 |
| u.t7ns | 30.66 | 3.47 | 291.9 | 294.1 | 81.4 | 80.0 | 1.122 |
| u.t10 | 29.87 | **3.45** | **298.0** | 293.3 | 76.4 | 80.0 | 1.120 |
| u.t5 | 31.42 | 3.45 | 290.4 | 288.2 | 70.9 | 81.4 | 1.092 |

**Both machines, round 1** ("both" = geometric mean of the two geomeans):

| variant | R5000 | R10000 | both | worse of the two |
| --- | --- | --- | --- | --- |
| **u.t5ns** | 1.168 | 1.134 | **1.151** | **1.134** |
| u.t5sp | 1.162 | 1.120 | 1.141 | 1.120 |
| u.t5 | 1.167 | 1.092 | 1.129 | 1.092 |
| u.t10 | 1.138 | 1.114 | 1.126 | 1.114 |
| u.t5ntm | 1.165 | 1.089 | 1.126 | 1.089 |
| u.t5O2 | 1.148 | 1.093 | 1.120 | 1.093 |
| u.t7 | 1.135 | 1.101 | 1.118 | 1.101 |
| u.sb1 | 1.115 | 1.096 | 1.105 | 1.096 |
| m.r5m (MIPSpro) | 1.124 | 1.068 | 1.096 | 1.068 |
| u.m3 | 1.087 | 1.075 | 1.081 | 1.075 |

**R5000, round 2** (2026-12-18, 144 runs, all checks OK, MP3 bit-identical
everywhere; the round-1 references reproduce within 1.5 %):

| variant | lame s | kern s | dhry | whet | linp | strm | geomean |
| --- | --- | --- | --- | --- | --- | --- | --- |
| g.base | 62.79 | 5.69 | 246.4 | 140.6 | 24.41 | 75.0 | 1.000 |
| u.t5 | **54.96** | 4.24 | 266.0 | 150.6 | **32.80** | 84.2 | **1.178** |
| **u.t5ns** | 55.99 | 4.22 | 266.0 | 150.4 | 29.49 | 85.7 | **1.158** |
| u.t10sp | 56.98 | 4.11 | 266.0 | 150.8 | 29.10 | 85.7 | 1.158 |
| u.t10 | 56.37 | **4.10** | 264.7 | 150.6 | 28.17 | 85.7 | 1.153 |
| u.t10ns | 57.89 | 4.14 | 263.5 | 150.6 | 29.10 | 85.7 | 1.151 |
| u.t7ns | 55.78 | 4.32 | 262.3 | 151.3 | 29.10 | 85.7 | 1.150 |
| u.sb1ns | 58.04 | 4.80 | 255.2 | 150.8 | 28.17 | 85.7 | 1.111 |

Linpack spreads by 10–15 % between rounds on the R5000 (u.t5 30.31–34.88,
u.t5ns 28.72–32.55 MFLOPS; both had 33.0 in round 1). Without linpack, u.t5
and u.t5ns are level (1.148).

**Both machines, round 2:**

| variant | R5000 | R10000 | both | worse of the two |
| --- | --- | --- | --- | --- |
| **u.t5ns** | 1.158 | 1.134 | **1.146** | **1.134** |
| u.t10sp | 1.158 | 1.126 | 1.142 | 1.126 |
| u.t10ns | 1.151 | 1.127 | 1.139 | 1.127 |
| u.t10 | 1.153 | 1.120 | 1.136 | 1.120 |
| u.t7ns | 1.150 | 1.122 | 1.136 | 1.122 |
| u.t5 | 1.178 | 1.092 | 1.134 | 1.092 |
| u.sb1ns | 1.111 | 1.132 | 1.121 | 1.111 |

u.t5ns leads both rounds and is the universal set. u.sb1ns, level with it on
the R10000, loses 4 % on the R5000 (lame +3.7 %, kernels +14 %).

## GCC 9.2 against GCC 15.2 (2026-12-14)

On the R10000, with the three best flag sets rebuilt by GCC 9.2
(`SGI_GCC/irix-gcc-9.2`, target `mips-sgi-irix6.5`). Without
`-mno-lxc1-sxc1`, all three GCC 9.2 lame binaries die with SIGBUS after
0.15 s (`lwxc1 $f2,t3(s5)` in `L3psycho_anal_vbr`: s5 = 0xffffffff800c56f8 and
t3 = 0xffffffff90015a24 sum to 0x100db11c in 32 bits, but to
0xffffffff100db11c in the CPU's 64-bit address adder). With the switch:

| variant | lame s | kern s | dhry | whet | linp | strm | geomean |
| --- | --- | --- | --- | --- | --- | --- | --- |
| g.base (gcc 15, suite) | 35.92 | 4.34 | 253.0 | 282.5 | 78.5 | 73.8 | 1.000 |
| **u.t5ns** (gcc 15.2) | 30.80 | 3.46 | 291.9 | 289.0 | 87.0 | 81.4 | **1.133** |
| u.sb1ns (gcc 15.2) | 28.48 | 3.61 | 291.9 | 297.6 | 80.6 | 81.4 | 1.131 |
| g9x.sb1ns (gcc 9.2 `-mno-lxc1-sxc1`) | 29.62 | 3.64 | 283.2 | 241.0 | 82.1 | 81.4 | 1.081 |
| g9x.t5ns (gcc 9.2 `-mno-lxc1-sxc1`) | 32.14 | 3.50 | 281.8 | 238.1 | 82.9 | 81.4 | 1.072 |
| g9x.t10 (gcc 9.2 `-mno-lxc1-sxc1`) | 32.44 | 3.53 | 298.0 | 238.1 | 80.6 | 80.0 | 1.070 |

Without the switch, GCC 9.2's linpack is 89.7 (t5ns), 82.9 (sb1ns) and 77.8
(t10) MFLOPS, so `-mno-lxc1-sxc1` costs GCC 9.2 about 8 % on linpack with
R5000 tuning. The ranking of the tunings is the same for both compiler
versions.

## GCC 15.2, 15.3 and 16.2 (2026-12-16)

On the R10000, built by SGI_Toolchain's own builds of each version (all with
patch 14), two flag sets: `u` = `-march=mips4 -mtune=r5000
-fno-schedule-insns -O3 -funroll-loops -mno-shared -flto -ffp-contract=off`
(the universal set) and `m3` = the same with `-march=mips3` and without
`-fno-schedule-insns`. Ratios to MIPSpro `-n32 -mips4 -O3 -IPA` (m.r5m =
1.00) in the same run; 3 rounds, medians, every check OK.

Run 1, the versions (16.2 with patches 01-14 only):

| variant | lame | kern | dhry | whet | linp | strm | geomean |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 15.2 `m3` | 1.01 | 1.08 | 1.12 | 0.92 | 0.95 | 1.05 | 1.018 |
| 15.2 `u` | 1.12 | 1.07 | 1.09 | 0.91 | 1.08 | 1.03 | 1.048 |
| 15.3 `m3` | 1.02 | 1.08 | 1.12 | 0.93 | 0.92 | 1.05 | 1.016 |
| 15.3 `u` | 1.12 | 1.04 | 1.09 | 0.92 | 1.07 | 1.03 | 1.044 |
| 16.2 `m3` | 1.00 | 1.06 | 1.10 | 0.98 | 1.01 | 1.05 | 1.033 |
| 16.2 `u` | 1.17 | 1.07 | 1.04 | 0.95 | 1.05 | 1.03 | **1.050** |

Run 2, 16.2 with the IRIX compatibility patches 15-22 (`g162c`) against
run 1's 16.2 binaries:

| variant | lame | kern | dhry | whet | linp | strm | geomean |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 16.2 01-14 `m3` | 1.00 | 1.06 | 1.10 | 0.98 | 1.00 | 1.03 | 1.030 |
| 16.2 01-14 `u` | 1.15 | 1.07 | 1.04 | 0.95 | 1.01 | 1.05 | 1.043 |
| 16.2 01-22 `m3` | 1.02 | 1.06 | 1.10 | 0.99 | 1.03 | 1.05 | 1.041 |
| 16.2 01-22 `u` | 1.15 | 1.07 | 1.04 | 0.98 | 1.05 | 1.05 | **1.057** |

- lame `u`: 31.03 s (MIPSpro 35.67 s).
- Whetstone gains from patch 18: `sin(x)*cos(x)` in its trig module is now
  one call of libm's `__dcis`, as MIPSpro does. The module takes 0.52 s
  instead of 0.57 s (MIPSpro 0.48 s); MWIPS 300.3 → 311.5 (`u`).
- The linpack difference (79.9 → 82.9 MFLOPS) is within the spread of single
  runs (79.2–82.1 for the same binary).

16.2 is the fastest version, and the compatibility patches cost nothing.

## GCC 16.2 on real programs: SGUG-RSE packages, Chocolate Doom and C++ (2026-12-17/18)

SGI_Toolchain 16.2.0-1 plus the fixes these runs found (patches 23–25 and
sysroot 03 for the packages, 23–27 for Doom), against GCC 9.2, the compiler
of the SGUG-RSE packages. 3 rounds (5 in mips3b), interleaved, medians;
every output checked. Variants:

| | Flags |
| --- | --- |
| B | `-std=gnu11 -O3 -g` (SGUG's flags, MIPS III) |
| C | `-std=gnu11 -march=mips4 -mtune=r5000 -fno-schedule-insns -O3 -funroll-loops -mno-shared -flto -ffp-contract=off` (the universal set) |
| Bnbl, Cnbl | B or C + `-mno-branch-likely` |
| D | SGUG-RSE 0.0.7beta's own binaries (GCC 9.2, `-O3 -g`) |
| E (Doom) | GCC 9.2 cross compiler, B's flags |
| U3 (Doom) | `-std=gnu11 -march=mips3 -mtune=r5000 -fno-schedule-insns -O3 -funroll-loops -mno-shared -flto` |
| U4 (Doom) | U3 + `-mno-branch-likely` |
| U8 (Doom) | U3 with `-mtune=sb1` |
| U11 (Doom) | `-std=gnu11 -march=mips3 -mtune=r5000 -O2 -mno-shared -mno-branch-likely -flto` |
| U10, U12, U13 (Doom) | U4 with `-O2`; U11 with `-fno-schedule-insns`; U4 without `-funroll-loops` |

**SGUG-RSE packages** (zstd 1.4.4 `-3`/`-19`/`-t`, sqlite 3.29.0
speedtest1, five Lua 5.3.5 scripts, libjpeg-turbo 2.0.2 compress and
decompress; geomean speed over 11 metrics, > 1 = first faster):

| ratio | R5000 (o2r5k) | R10000 (o2r10k) |
| --- | ---: | ---: |
| B/D | 1.023 | 1.028 |
| C/D | 1.079 | 1.041 |
| **Cnbl/D** | **1.081** | **1.075** |
| Bnbl/B | 0.997 | 1.011 |
| Cnbl/C | 1.001 | 1.033 |

zstd decompression is the one test where every GCC 16.2 variant is slower
than SGUG's GCC 9.2 (R5000: B 1.3 %, C 7.5 %, Cnbl 6.1 %). Patch 32 (below)
turns that around.

- On the R10000 the cause was branch-likely (the zd section of
  `sgug_compare/README.md`).
- On the R5000 (`zs1`, 5 rounds) each variant takes one flag out of Cnbl.
  Without `-flto`, zd is 3.9 % faster (6.93 against 7.20 s; SGUG 6.74 s).
  Without unrolling, with `-march=mips3`, or with the first scheduling pass
  on, it is 1.1–1.6 % faster. `-mno-shared` and `-mtune=r5000` make no
  difference.
- With LTO the zstd sequence decoder is inlined into one 20.7 KB function.
  A profile (`o2_logs/profiling_r5k/`, one run each) puts 216 ms (6.4 %)
  more in it than in the separate function of the build without LTO (3598
  against 3382 ms), on `$sp` loads and stores, calls and branches: the
  merged function spills more (528 `$sp` loads against 157).
- 17–18 % of zd in every build, SGUG's included, was libgcc's
  `__bswapsi2`/`__bswapdi2`: MIPS III/IV have no byte-swap instruction.
  **Patch 32** expands `__builtin_bswap32/64` inline (`bswap1/`, R5000, 5
  rounds, median user seconds, all outputs identical):

  | test | K31 | K32 | KB31 | KB32 | D | K31/K32 | KB31/KB32 | D/K32 |
  | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
  | zd | 6.50 | 5.24 | 6.31 | 5.16 | 6.09 | **1.240** | **1.223** | 1.162 |
  | zc3 | 6.36 | 5.70 | 6.26 | 5.68 | 6.40 | 1.116 | 1.102 | 1.123 |

  K = the universal set + `-mno-branch-likely`, KB = `-O3 -g`; 31 = patches
  23–31, 32 = with patch 32; D = SGUG's binary. zd was 6.3 % slower than
  SGUG's (D/K31 0.937) and is now 16 % faster. zstd's text grows 1.7–2.3 %.

**Chocolate Doom** (`-timedemo` demo1–3 of `doom1.wad`, fps; geomean over
the demos, relative to E on the same machine):

| variant | R5000 (r5k1) | R10000 |
| --- | ---: | ---: |
| B | 1.029 | 0.954 (lto1) |
| C | 1.207 | 1.140 (lto1) |
| Cnbl | 1.220 | 1.153 (lto1) |
| C + PGO | 1.267 | 1.169 (lto1) |
| U3 | 1.221 | 1.111 (mips3b) |
| U4 | 1.207 | 1.152 (mips3b) |
| U8 | 1.136 | 1.153 (mips3b) |
| U11 | 1.056 | 1.155 (mips3b) |

- Compare rows of different runs with care: M3 (`-march=mips3 -mtune=r5000
  -O3 -funroll-loops -flto`) measured 1.051 against E in one R10000 run and
  1.098 in another.
- **On the R10000, U4, U8 and U11 are level; on the R5000, U8 loses 5.9 %
  and U11 12.6 % against U4.** For a MIPS III binary for both CPUs, U4 is the
  best measured ("both" 1.179, U3 1.165, U8 1.144, U11 1.104).
- **What the 12.6 % of U11 is made of** (R5000). r5k2 put 7.9 % on the
  first scheduling pass and 6.3 % on the missing unrolling. Most of that
  was data placement: U11 and U10 have two hot global variables on two
  pages, U12 on one ([below](#lto-partitions-and-the-r5000s-micro-tlb-2026-12-1819)).
  Rebuilt with one LTO partition (r5k7), the scheduling pass gains 1.0 %
  (U11o/U12o), missing unrolling costs 6.1 % (U13o/U4o 0.939), and `-O2`
  instead of `-O3` 1.3 % (U10o/U4o 0.987). On the R10000 the scheduling
  pass costs 1.4 % (U2/U3 0.986 in mips3a).
- **Caution: on the R5000, Doom is sensitive to data placement.** The 11 %
  between U10 and U4 is not `-O3`'s passes (r5k3–r5k5). Each of six single
  `-O3` flags added to U10 recovered all of it; three others, and
  `-falign-functions=64`, left it as slow, although the drawing code is the
  same in all of these builds. The cause is the R5000's 4-entry data
  micro-TLB and two global pointers that the balanced LTO partitioning
  makes the column loop reload
  ([below](#lto-partitions-and-the-r5000s-micro-tlb-2026-12-1819)). The
  R10000 did not show this.
- MIPS IV gives Doom nothing: with the same other flags, U3/C is 1.012 on the
  R5000 and 0.987 on the R10000.
- PGO (C + PGO against C) gives 4.9 % on the R5000 and 2.5 % on the R10000,
  with a profile trained on the R10000.

**C++** (R5000 only, 2026-12-18, `cxxbench_r5k/`): five C++98 programs:
- a ray tracer;
- STL containers and strings;
- abstraction (iterators, functors);
- object churn with virtual calls and `new`/`delete`;
- exceptions (10,000 throws through 8–15 frames with destructors).

GCC 16.2 links libstdc++ statically. SGUG's GCC 9.2 (`-O3 -g`) and MIPSpro
7.4.4m (`-n32 -mips4 -r5000 -O3 -IPA` with the IEEE-safe options) were built
on the O2. User CPU speed relative to GCC 9.2, 3 rounds, all outputs
correct:

| program | GCC 16.2 `-O3 -g` | universal set | U4 (MIPS III) | MIPSpro |
| --- | ---: | ---: | ---: | ---: |
| ray | 0.986 | 1.120 | 1.041 | 1.034 |
| cont | 1.140 | 1.142 | 1.138 | 0.868 |
| abst | 0.971 | 1.253 | 1.325 | 1.390 |
| objs | 1.722 | 1.720 | 1.723 | 1.172 |
| exc | 1.206 | 1.021 | 1.021 | 1.629 |
| **geomean** | **1.178** | **1.230** | **1.225** | **1.190** |

- `objs` is 72 % faster with GCC 16 whatever the flags. The compiler and
  its library are both newer, and their shares were not separated.
- The universal set costs 15 % on exceptions against `-O3 -g`. All of it is
  `-mno-shared` (0.842 alone, 3 rounds). With `-fno-dwarf2-cfi-asm` added,
  the universal set's `exc` is at 1.007 and `-O3 -g -mno-shared`'s at 1.012
  (`exc2/`, `exc3/`). Patch 30 makes that switch the default: 0.979 and
  1.011 without it (`exc4/`; e10 is the same file as the 1.007 build, see
  below).
  - `-mno-shared` makes gas write `.eh_frame` with `sdata4` addresses.
  - libstdc++/libgcc's tables use absolute ones.
  - Mixed encodings send libgcc's unwinder to its slow FDE search.
  - The universal-set build ran at 1.007 in exc3, 0.979 in exc4 and 1.004
    in exc6, as the same file, with rounds within 0.1 % in each run. An
    identical binary can move by about 3 % between uploads on the R5000.
- **Patch 31 makes throwing 1.68× faster** (`exc6/`, user time against `-O3
  -g` before the patch, 3 rounds): `-O3 -g` 1.674, `-O3 -g -mno-shared`
  1.681, universal set 1.679, MIPSpro 1.346. GCC was 1.35× slower than
  MIPSpro at throwing and is now 1.25× faster (9.78 against 12.20 s).
  - A profile (`o2_logs/profiling_r5k/`) put 36 % of a throw in libgcc's
    `uw_update_context_1`, whose loop walks every DWARF register column
    (189 on MIPS) for every frame. IRIX code uses 67.
- With the shared `libstdc++.so` (`exc5/`), `-mno-shared` costs nothing
  (1.002 against `-O3 -g`, also before patch 30), and the static library
  is 3.3 % faster.

## LTO partitions and the R5000's micro-TLB (2026-12-18/19)

Why Doom builds with the same drawing code differed by 10 % on the R5000,
and what `-flto-partition=one` does. All on o2r5k (R5000) unless stated;
SGI_Toolchain 16.2.0 + patches 23–32. Patch 33 then made one partition
the default: its default link of the five programs below has the code of
the patch-32 toolchain with `-flto-partition=one`, byte for byte
(`o2_logs/gcc16_irix_compat/ltopart_p33/`).

**The mechanism.**

- The R5000 translates data addresses through a 4-entry micro-TLB. Up to
  four 4 KB pages per loop iteration are free; from the fifth on, every
  access costs about a cycle more (12.7 → 17.3 ns per load, 8.9 → 13.2 ns
  per store). A store takes an entry of its own even on a page the loop
  also reads. Instruction fetch holds two pages.
- GCC's default LTO partitioning (balanced; Doom gets 9 partitions) makes
  each variable used from two partitions a hidden global symbol. GCC then
  assumes that any pointer store can change it, and Doom's `R_DrawColumn`
  reloads `dc_source` and `dc_colormap` after each frame buffer store.
- Texture, colormap and frame buffer are 3 pages. With the two globals on
  one page the loop uses 4 pages, on two pages 5. Which one a build gets
  depends on where the linker puts them, so unrelated flags flip it.
- With `-flto-partition=one` the variables stay local and the loop keeps
  them in registers.

**Doom, the layout moved on purpose** (lay1: the universal set relinked
with a data pad in front; demo3, 4 rounds, median user seconds):

| | balanced, globals on one page | balanced, on two pages | one partition |
| --- | ---: | ---: | ---: |
| user s (3 pads each) | 14.57–14.92 | 16.18–16.32 | 13.48–13.65 |
| CPU against one partition | 1.072 | 1.198 | 1 |

**Doom, the flags without the placement** (r5k7: MIPS III builds linked
with one partition; geomean of demo1–3, against U4o =
`-march=mips3 -mtune=r5000 -fno-schedule-insns -O3 -funroll-loops
-mno-shared -mno-branch-likely -flto -flto-partition=one`):

| change | fps | CPU |
| --- | ---: | ---: |
| balanced partitions (U4) | 0.945 | 1.060 |
| `-O2` instead of `-O3` (U10o) | 0.987 | 1.007 |
| no `-funroll-loops` (U13o) | 0.939 | 1.070 |
| `-O2`, no unrolling (U12o) | 0.936 | 1.073 |
| `-O2`, no unrolling, first scheduling pass on (U11o) | 0.945 | 1.061 |

The first scheduling pass gains 1 % (U11o/U12o); r5k2's −7.9 % for it
was U11's two pages. F3, F4, F6 and F9, picked because their globals sit
on two pages, ran 9 % behind F12 (r5k6), as predicted; their code is
nearly U10's, so this mainly confirms the page check.

**SGUG packages** (one1r: universal set + patch 32, user time balanced /
one partition, > 1 = one partition faster, 3 rounds): sqlite 1.031, Lua `string`
1.037, zstd -3 0.998, zstd -d 1.010, the other Lua scripts and libjpeg
0.995–1.007.

**R4400** (emulator instruction count, `emu_r4400/ucount2*`): U4o executes
8.5 % fewer user-mode instructions than U4. With patch 32, zstd -3
executes 15 % and zstd -d 20 % fewer instructions (MIPS III, `-O3 -g`).

**Cost at link time** (build host, universal set, median of 3):

| program | `-flto=8` | `-flto` (serial) | one partition |
| --- | ---: | ---: | ---: |
| sqlite | 3.4 s, 136 MB | 23.1 s, 136 MB | 26.8 s, 398 MB |
| zstd | 3.9 s, 191 MB | 15.1 s, 191 MB | 13.1 s, 409 MB |
| Doom | 2.1 s, 138 MB | 11.0 s, 140 MB | 11.0 s, 352 MB |
| tjbench | 1.4 s, 96 MB | 6.5 s, 97 MB | 6.3 s, 324 MB |
| lua | 1.6 s, 90 MB | 5.4 s, 90 MB | 6.5 s, 188 MB |

**A GCC prototype keeps the parallel link** (na1, not a patch yet): with
`DECL_NONALIASED` set at WPA on scalar variables whose address the
program never takes, the balanced `-flto=8` build loads no global in the
drawing loops either. Doom: fps 1.010, CPU 0.987 against one partition
(the stock balanced link: 0.945 and 1.061).

**R10000** (o2r10k, 2026-12-19, the toolchain with patch 33; write-up
in `o2_logs/gcc16_irix_compat/ltopart_p33/README.md`):

| | against | result |
| --- | --- | ---: |
| Doom, balanced → one partition, MIPS III (U4 → U4o) | GCC 9.2 fps | 1.179 → 1.255 |
| Doom, balanced → one partition, universal set (Nb → No) | GCC 9.2 fps | 1.193 → 1.282 |
| Doom, the patch-33 default link (L; No's `.text`) | GCC 9.2 fps | 1.264 |
| SGUG, patches 23–31 / 23–32 / + one partition (P31, P32, O32) | GCC 9.2 | 1.094 / 1.118 / 1.125 |
| synthetic suite, g16L.u (patches 23–33) | MIPSpro `-r5000` | 1.086 |
| synthetic suite, MIPSpro `-r10000` | MIPSpro `-r5000` | 1.073 |
| synthetic suite, g162c.u (patches 01–22) | MIPSpro `-r5000` | 1.061 |
| synthetic suite, GCC 9.2 `-mno-lxc1-sxc1` | MIPSpro `-r5000` | 1.008 |

L and No run identical code, so their difference (1.264 against 1.282)
is the noise of that run. A repeat the same afternoon with the same
binaries gave L 1.239 and No 1.209, U4 → U4o 1.159 → 1.233, SGUG 1.092 /
1.120 / 1.125 and the synthetic order g16L.u 1.072, MIPSpro `-r10000`
1.058, g162c.u 1.045, GCC 9.2 0.990: Doom on the R10000 varies by about
±3 % between runs of one binary, SGUG by a few tenths of a percent. The one loss of g16L.u against g162c.u is the
kernels' `switch` loop (1.390 against 1.280 s): its 37 branch-likely
instructions are gone (patch 28). Soft ECC errors (DIMM slot 8, data bit
56) slowed two sqlite runs 2× during the SGUG part of the first run; the
medians use the clean rounds. After the DIMMs of slots 7 and 8 were
swapped, the repeat and a 15-minute memory test logged none.

**Run-to-run differences.** An ssh login takes 1.3–1.5 s of wall time
from a benchmark on the R5000; status checks during the runs above made
single runs 3–21 % slower in fps but not in user time. Without them, one
Doom binary varies by ±2 % in user time (quiet1, 8 runs). That rest is
the L2: IRIX colours physical pages for the virtually indexed L1 only, so
every process gets different conflicts in the 1 MB direct-mapped L2; a
512 KB buffer read in a loop took 172–221 ns per line in 30 processes,
correlated 0.999 with its number of conflicting pages
(`profiling_r5k/physp/`).

## R5000 against R10000, same binaries

The test package `sgi-cpubench-20261213` (`quick`, all programs at `-O2`)
on o2r5k, as a fraction of the R10000 (above 1.00 = the R5000 is faster):

| program | gcc 9.2 | gcc 15 | gcc 15 LTO | clang | MIPSpro |
| --- | --- | --- | --- | --- | --- |
| lame (wall s) | 63.1 s, 0.59× | 63.7 s, 0.59× | 63.8 s, 0.58× | 79.4 s, 0.44× | 68.0 s, 0.54× |
| kernels (CPU s) | 5.56 s, 0.79× | 5.89 s, 0.75× | 5.83 s, 0.76× | 6.80 s, 0.69× | 5.59 s, 0.69× |
| dhrystone | 247, 0.98× | 247, 0.96× | 247, 0.95× | 169, 0.98× | 200, 0.80× |
| whetstone | 124, 0.53× | 141, 0.47× | 141, 0.47× | 129, 0.48× | 133, 0.47× |
| linpack | 25.9, 0.31× | 24.3, 0.31× | 24.7, 0.31× | 22.9, 0.33× | 25.7, 0.32× |
| stream triad | 72.7, 0.97× | 73.8, 0.98× | 73.8, 0.98× | 71.6, 1.03× | 81.4, 1.08× |

- Integer code that fits in L1 runs at the same speed on both CPUs.
- Floating point is where the R10000 pulls ahead (whetstone ~0.5×, linpack
  ~0.31×).
- The R5000's L2 reads only 120–170 MB/s, against ~1150 MB/s on the R10000;
  main memory is the same on both (71–91 MB/s read).
- clang's lame is the fastest on the R10000 (35.0 s) and the slowest on the
  R5000 (79.4 s): its code needs the out-of-order core more than GCC's does.

## Why MIPSpro's matmul is 2× faster

From `flag_tuning_r5k/matmul_analysis/` (R5000, tuned flags): 80 calls × 64³ =
21 M multiply-adds take ~5.8 cycles each with GCC and ~2.5 with MIPSpro
(0.61 s against 0.26 s).

- **GCC** unrolls the k loop 8×, but the eight `madd.d` form one serial
  dependency chain on the accumulator `s`, each with two loads, and `b` is
  walked down a column. The loop is bound by the `madd` latency and by misses on
  `b`. Interchange and unroll-and-jam (both on at `-O3`) give up because the
  nest is not perfect: `s = 0.0` comes before the k loop and `c[i][j] = s` after
  it (`-fopt-info`: "Guard edge … is not around the loop").
- **MIPSpro's loop-nest optimiser** (seen with `-CLIST:=ON`):
  1. turns `s` into `c[i][j]` (scalar expansion), which makes the nest perfect;
  2. tiles j by 24 and k by 30, so the part of `b` in use stays in L1;
  3. unrolls and jams i and j 4×4: 16 independent accumulators, 8 loads per
     16 multiply-adds.

  Each `c[i][j]` still sums its products in the same k order, so this is legal
  under strict IEEE and the checksum is unchanged.
- **Other compilers:** GCC 15.2 keeps the serial chain even when the nest is
  rewritten as a perfect one; with Graphite it reports "loop nest optimized"
  but the code stays the same. GCC 14.3 on x86-64 vectorises the outer j loop
  (no tiling), which MIPS cannot do for doubles. clang 18 only unrolls the inner
  loop 4× and refuses interchange and unroll-and-jam even when forced.
  MIPSpro's optimiser lives on as Open64.

## Sources

The measurements were made in two sibling projects of this workspace. Paths
are relative to each project.

**SGI_O2_Install** (the O2 installation and measurement log; not public):

- `doc/quick_manual/cpu_benchmark.md`: the full write-up (suite on the R10000,
  R5000 comparison, R10000 and R5000 flag tuning).
- `o2_logs/sgi_benchmark/flag_tuning/`: R10000 MIPS III tuning (2026-12-13),
  `analysis.md`, `build.sh`.
- `o2_logs/sgi_benchmark/flag_tuning_r5k/`: R5000 tuning (2026-12-14),
  `README.md`, `RESULTS_DETAILED.md`, `round1/`, `round2/`,
  `round3_mipspro_feedback/`, `matmul_analysis/`, `scripts/` (build, run and
  PGO scripts).
- `o2_logs/sgi_benchmark/flag_tuning_universal/`: the universal flag set and
  the GCC 9.2 comparison, `README.md`, `res_r5k/`, `res_r10k/`, `res2_r10k/`,
  `res2_r5k/` (R5000 round 2, 2026-12-18), `res3_r10k/`, `res4_r10k/`,
  `scripts/`.
- `o2_logs/sgi_benchmark/o2-r10k/`, `o2-r10k-fix/`, `r5k-20261214/`: the raw
  suite runs.
- `o2_logs/gcc16_irix_compat/`: the GCC version comparison and the IRIX
  compatibility tests (2026-12-16), `README.md`, `speed/res_r10k.md` (run 1),
  `speed/res2_r10k.md` (run 2), build scripts.
- `o2_logs/sgug_compare/`: GCC 16.2 against the SGUG-RSE packages
  (2026-12-17/18), `README.md`, `res1/`–`res3/` (R10000), `res_r5k/`
  (R5000), `zd/` (zstd decompression and branch-likely), `scripts/`.
- `o2_logs/sgug_compare/doom/`: Chocolate Doom, GCC 16.2 against GCC 9.2,
  PGO, LTO and the MIPS III search (2026-12-18), `README.md`, `summary.txt`,
  `summary-pgo1.txt`, `lto1-summary.txt`, `mips3a-summary.txt`,
  `mips3b-summary.txt`, `r5k1-summary.txt` and `r5k2-summary.txt` (R5000;
  r5k2 is the split of U11), `scripts/`.
- `o2_logs/r5k_2026-12-18/`: the R5000 run of 2026-12-18 (RTC, SGUG-RSE
  install, compiler tests, the benchmark chain).
- `o2_logs/sgug_compare/zs1/`: zstd decompression on the R5000, one flag of
  Cnbl at a time (2026-12-18).
- `o2_logs/sgug_compare/doom/r5k3/`, `r5k4/`: Doom `-O2` against `-O3` on
  the R5000; `emu_r4400/`: the R4400 instruction count in the iris
  emulator.
- `o2_logs/cxxbench_r5k/`: the C++ suite on the R5000; `exc2/` and `exc3/`
  split the exception cost of the universal set, `exc4/` times patch 30,
  `exc5/` the shared `libstdc++.so`, `exc6/` patch 31.
- `o2_logs/profiling_r5k/`: PC-sampling profiles on the R5000 (a profiler
  that works with GNU ld output: SpeedShop's `ssrun` crashes on it).
- `o2_logs/gcc16_irix_compat/bswap_p32/`, `o2_logs/sgug_compare/bswap1/`:
  patch 32 (inline byte swaps), its tests and the zstd timing.
- `o2_logs/sgug_compare/doom/` lay1, r5k6, r5k7, quiet1, na1 (README
  "The cause: the R5000's data micro-TLB and LTO partitions"),
  `emu_r4400/ucount2*`; `o2_logs/sgug_compare/one1r/` and `ltocost/`
  (README sections at the end); `o2_logs/profiling_r5k/utlb/`, `utlb2/`,
  `physp/`: the micro-TLB, one LTO partition and the L2 placement.
- `o2_logs/sgi_benchmark/pr78176_r10k/`, `pr78176_r5k/`: the cost of
  `-mno-lxc1-sxc1` (GCC 15.2 on the R10000, GCC 16.2 on the R5000).

**SGI_Benchmark** (`../SGI_Benchmark` from this repository):

- `CLAUDE.md`, "Measured facts about the compilers": the R5000 kernels, the
  `-O3`/unroll finding, the emulator warning.
- `gcc92_bug.md`: the `lwxc1` defect (PR target/78176), its scope in GCC 15,
  and the reproducer `bugs/lwxc1/`.
- `vocab/gcc.mk`, `compilers/gcc15-n32.mk`: the level definitions and the C
  dialect findings (`gnu23`, strict ISO).
- `PORTING.md` §0b.8: the dead-code fixes in dhrystone, whetstone and kernels.
