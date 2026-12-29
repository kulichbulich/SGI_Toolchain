# SGI_Toolchain — GCC 16 cross compiler for IRIX 6.5, with LTO

A Linux-hosted cross toolchain for SGI machines running IRIX 6.5 (Indy,
Indigo2, O2, Octane, ...):

| | |
|---|---|
| target | `mips-sgi-irix6n32` — MIPS, big-endian, **N32** ABI by default |
| compiler | GCC 16.2.0: C, C++ (with libstdc++), **LTO** with the linker plugin |
| binutils | GNU binutils 2.23.2 (`as`, `ld` with plugin support, `gcc-ar`/`gcc-nm`/`gcc-ranlib`) |
| debugger | GDB 18.1 for remote targets, such as the GDB stub of the iris emulator |
| ABIs | n32 (default, `-mips3`), o32 (`-mabi=32`, `-mips2`), n64 (`-mabi=64`, `-mips4`) |
| sysroot | IRIX 6.5 headers and libraries, shipped inside the toolchain |
| host | x86_64 Linux (aarch64 builds from source too) |

It follows [pdaxrom/irix-gcc](https://github.com/pdaxrom/irix-gcc), which
brings IRIX support back to current GCC; its GCC patches and sysroot are used
here (the sysroot with two header fixes). What this repository adds:

* **Working LTO.** pdaxrom's binutils 2.20.1 is older than the 2.21 GCC needs
  for a linker plugin, so `-flto` silently fell back to fat objects through
  `collect2`, which never looks inside `.a` archives. With binutils 2.23.2
  (the version sgug-rse uses for IRIX) objects are slim, functions are inlined
  across translation units, and LTO reaches into static libraries built with
  `gcc-ar`.
* **libstdc++ builds with the newer assembler** (see
  `patches/gcc-16.2.0/11-irix-debug-defaults.diff`): a driver spec re-enabled
  debug info after `-g0`, which made gas 2.23.2 reject a libstdc++ source.
  `-g0` now means no debug info again.
* **C++ exceptions work.** The IRIX port uses DWARF column 64 for the return
  address, but GCC never recorded that column when a prologue saved `$31`,
  so every unwind read a stale return address and a `throw` crashed or ended
  in `std::terminate` (also with pdaxrom's toolchain)
  (`12-irix-return-column-cfi.diff`). There is also a shared `libgcc_s.so.1`
  again, so an exception thrown inside `libstdc++.so` reaches the program
  (`13-irix-shared-libgcc.diff`). Throwing is 1.68× faster than with an
  unpatched unwinder, which walked all 189 MIPS register columns for every
  frame; on an R5000 O2 that is 1.25× faster than MIPSpro 7.4
  (`31-irix-dwarf-frame-registers.diff`).
* **Byte swaps are inline.** MIPS III and IV have no byte-swap instruction,
  so `__builtin_bswap32/64` and the byte-order macros built on them called
  libgcc. They are now a few shifts and masks
  (`32-mips-open-code-bswap.diff`); zstd decompresses 22–24 % faster on an
  R5000 O2.
* **`thread_local` works in C++.** IRIX has no TLS that GCC could use, so
  libgcc emulates it. C was fine; in C++ the destructors of namespace-scope
  `thread_local` objects never ran, and those of function-scope ones ran on
  memory that was already freed (`34-…`, `35-…`).
* **Safe multiplications on the R10000.** IRIX works around an erratum of the
  R10000 in its interrupt handler. If a `mult` or `div` is in a delay slot,
  that code can send the program to a wrong place. GCC puts them there, so a
  program could get a wrong result now and then. This GCC does not, like
  MIPSpro (`36-irix-mult-div-placement.diff`). Details:
  [doc/toolchain-error.md](doc/toolchain-error.md).
* **Safe atomic operations on the R10000.** Before revision 3.0 its `ll`/`sc`
  loops need a branch-likely instruction, as in IRIX's libc and libpthread.
  GCC has `-mfix-r10000` for that, but used it only with `-march=r10000`. Here
  it is always on, also in libstdc++ (`37-irix-fix-r10000-default.diff`).
  An atomic operation takes up to 34 ns longer on a 195 MHz R10000; ordinary
  C++ programs run at the same speed. `-mno-fix-r10000` turns it off.
* **A GDB that prints whole backtraces.** GDB removed the IRIX target
  in version 7.9 and, since version 15, loses callee-saved registers on MIPS
  (`patches/gdb-18.1/`). See [Debugging](#debugging).
* **Relocatable.** The sysroot sits inside the toolchain and the IRIX specs
  find `crt1.o`, `crtn.o` and `/usr/lib32/mips3` through the driver's sysroot
  (`patches/gcc-16.2.0/10-irix-relocatable-sysroot.diff`). Unpack the
  toolchain anywhere; nothing refers to the directory it was built in.
* **Compatible with IRIX and MIPSpro code.** `long double` is IRIX's pair of
  doubles, computed by the libc routines MIPSpro calls; struct arguments,
  `dynamic_cast`, the C99 library, `-lGL` linking and libstdc++'s formatted
  input match IRIX. See [Compatibility](#compatibility-with-irix-and-mipspro).
* **Packages and tests.** `make package` produces a tarball and a `.deb`, and
  `make check` builds test programs for every ABI and a script that runs them
  on IRIX. All of them pass on IRIX 6.5, on a real O2 (R10000) and in the iris
  emulator (Indy, R4400).

## Install a prebuilt package

`deploy/` holds the packages (after `make package`). 16.2.0-3 is the first release
with GDB 18.1, the C++ `thread_local` fixes and the two R10000 fixes (patches 36
and 37). Programs for an R10000 that were built with an older release should be
built again:

```sh
# x86_64 Linux with glibc 2.38 or newer: unpack anywhere
tar xJf irix-gcc-16.2.0-n32-linux-x86_64.tar.xz -C ~/opt
. ~/opt/irix-gcc-16.2.0-n32/env.sh          # puts bin/ on PATH

# Debian / Ubuntu: installs into /opt/irix-gcc-16.2.0-n32
sudo apt install ./irix-gcc-n32_16.2.0-3_amd64.deb
```

Both packages are built on Ubuntu 24.04 and need glibc 2.38 or newer
(`ldd --version`): Ubuntu 24.04, Debian 13, Fedora 39, RHEL 10 and later. On
older distributions build from source, or use the `Dockerfile` (Ubuntu 22.04).

## Build from source

Requirements: a Linux host with GCC (C and C++), make, patch, tar, xz, bzip2,
wget or curl, and `git lfs` to fetch the sysroot. About 8 GB of disk under
`tmp/`; roughly 10 minutes with 8 jobs on a current desktop CPU.

```sh
sudo apt install build-essential bison flex texinfo file wget xz-utils bzip2 patch zlib1g-dev git-lfs \
                 libexpat1-dev libncurses-dev python3
git lfs install
git clone <this repository> SGI_Toolchain && cd SGI_Toolchain
git lfs pull                 # files/irix65-dev.tar.xz (the sysroot)

make                         # -> tmp/install/irix-gcc-16.2.0-n32
make check                   # host-side checks, IRIX test binaries in tmp/check
make package                 # -> deploy/*.tar.xz, deploy/*.deb, deploy/SHA256SUMS
```

`make` downloads GCC, binutils and GCC's prerequisites (GMP, MPFR, MPC, ISL)
into `tmp/downloads` and checks them against `SHA256SUMS`. Put the tarballs
there yourself to build offline.

| variable | default | |
|---|---|---|
| `JOBS` | `8` | parallel make jobs |
| `PREFIX` | `tmp/install/irix-gcc-16.2.0-n32` | install directory |
| `WORK` | `tmp` | downloads, sources, build trees |
| `CONFIG` | `config-irix65-n32.inc` | versions and configure options |
| `GDB_PYTHON` | `no` | `python3` builds GDB with Python; that GDB then needs the build host's `libpython3` |

Each stage leaves a stamp in `tmp/stamps`; an interrupted `make` continues
where it stopped. `make clean` removes build trees and stamps, `make
distclean` all of `tmp/`.

## Use

```sh
. tmp/install/irix-gcc-16.2.0-n32/env.sh

mips-sgi-irix6n32-gcc -O2 hello.c -o hello                 # n32, mips3
mips-sgi-irix6n32-gcc -O2 -mabi=32 hello.c -o hello.o32    # o32, mips2
mips-sgi-irix6n32-g++ -O2 app.cpp -o app

# LTO: archive with gcc-ar (plain ar writes no LTO symbol index)
mips-sgi-irix6n32-gcc -O2 -flto -c a.c b.c
mips-sgi-irix6n32-gcc-ar rcs libab.a a.o b.o
mips-sgi-irix6n32-gcc -O2 -flto main.c -L. -lab -o app
```

For CMake/autotools use `--host=mips-sgi-irix6n32` / a toolchain file with
`CMAKE_SYSROOT=$IRIX_SYSROOT`; for LTO set `AR`, `NM` and `RANLIB` to the
`gcc-ar`, `gcc-nm` and `gcc-ranlib` wrappers.

### C++ programs on IRIX

`g++` links `libstdc++.so.6` and `libgcc_s.so.1` dynamically by default, and
IRIX does not have them. Either link them statically (one self-contained
binary, the simplest to deploy):

```sh
mips-sgi-irix6n32-g++ -O2 -static-libstdc++ -static-libgcc app.cpp -o app
```

or copy both libraries from `mips-sgi-irix6n32/lib32/` (n32; `lib/` is o32,
`lib64/` n64) to the machine and point the run-time linker at them
(`LD_LIBRARYN32_PATH=<dir>` for n32, `LD_LIBRARY_PATH` for o32,
`LD_LIBRARY64_PATH` for n64), or link with `-Wl,-rpath,<dir on IRIX>`. Do not
mix in another GCC's `libgcc_s.so.1` (SGUG ships GCC 9's in
`/usr/sgug/lib32`). A C program needs neither library, unless it links a
shared library that this GCC built: that one refers to `libgcc_s.so.1`, and
the program then does too. Linking the library with `-static-libgcc` avoids it.

### Notes on the target

* `-mips3` is the default for n32 and runs on every IRIX 6.5 machine
  (R4000 and later). `-mips4` binaries need an R5000/R8000/R10000 or newer;
  they do not run on an R4400 Indy.
* n64 binaries need a 64-bit IRIX kernel (not the Indy).
* `-g` produces DWARF 3. IRIX's `dbx` 7.3.6 does not read it (it calls the
  program `*STRIPPED*`); with `-gdwarf-2` it recognises the debug info, but
  did not find the functions in our test. Use GDB, see [Debugging](#debugging).
* GCC 15 and later compile C as `-std=gnu23` by default, and in C23 `bool` is a
  keyword: the sysroot's `curses.h` (`typedef char bool;`) then fails to
  compile. Use `-std=gnu17` or `-std=gnu99`. Avoid the strict `-std=c99`/
  `-std=c89`: they make the IRIX headers hide POSIX (`strdup`, ...).
  * C23 also reads the IRIX signal-handler type `void (*)()` as
    `void (*)(void)`. The sysroot is patched so that under C23 handlers are
    `void (*)(int)`, and `signal (SIGINT, handler)` compiles.
    Code that worked around the unpatched headers by casting handlers to
    `void (*)(void)` (the IRIX SDL2 port does) now fails the other way:
    build it with `-std=gnu17`, or cast to `__typeof__(SIG_DFL)`, the
    handler type of whichever headers are in use.
  * Other K&R-style function pointers in IRIX headers (`makecontext`, …)
    still need `-std=gnu17` or a cast.
* `-rdynamic` exports the program's own functions to `dlsym`, as on Linux
  (CMake passes it).
* `-pthread` links `libpthread` (also into shared libraries) and defines
  `_SGI_MP_SOURCE`, so `errno` is per-thread in every file, not only in files
  that include `<pthread.h>` (in C++ only if `<pthread.h>` comes before
  `<errno.h>`). A plain `-lpthread` does not do the latter. There, a value
  that libc stored in `errno` survives a thread switch (`libpthread` restores
  it), but one the program stored itself, as in `errno = 0` before
  `strtol`, does not.
* The IRIX headers declare the C99 additions (`round`, `trunc`, `<complex.h>`,
  ... and, in strict `-std=c99`/`-std=c11` modes, also `snprintf`) only when
  `__c99` is defined, as MIPSpro `-c99` does. GCC defines it for `-std=c99`
  and later (including the default) and for C++. o32 has no C99 library
  (IRIX's `/usr/lib` predates it).

* `__thread` and `thread_local` work in programs and shared libraries, in
  every thread; each access is a call into libgcc (emulated TLS).
* A program or library may need more than 64 KB of GOT (about 16,000 global
  symbols): `ld` splits it, one GOT per group of object files. It cannot
  split a single object, and an LTO link is one. LTO *programs* stay small,
  because their variables are local to the link. An LTO *shared library*
  that exports that many symbols fails with `relocation truncated to fit:
  R_MIPS_GOT_DISP`; add `-mxgot`, or `-flto-partition=balanced` on the link
  line.

### Debugging

`mips-sgi-irix6n32-gdb` runs on the host and debugs through a GDB stub. It
was tested with the iris emulator (v2026.12.18 and a build of November 2026),
whose stub stops the whole machine:

```sh
iris --config iris.toml --gdb-port 1234     # see below: not the release binary
mips-sgi-irix6n32-gdb app \
    -ex 'set architecture mips:isa64' -ex 'set endian big' -ex 'set mips abi n64' \
    -ex 'set mips mask-address off' -ex 'set remotetimeout 60' \
    -ex 'target remote 127.0.0.1:1234'
```

* iris describes its stub in the
  [GDB stub](https://github.com/techomancer/iris/blob/v2026.12.18/debug.md#gdb-stub)
  chapter of `debug.md`: these settings, the supported commands, the registers.
* Breakpoints need an iris built without the `lightning` feature, which the
  release binaries have. We used `cargo build --profile developer --features
  developer`.
* `set mips abi n64` is about the registers, which are 64 bits wide; the
  debug info of an n32 program is read as n32 all the same.
* The CPU of a developer build waits after the start, and again after GDB's
  `detach`, until you send `start` to the monitor (`nc 127.0.0.1 8888`).
* The stub knows no processes. A breakpoint at an address that another
  program uses too stops there as well: link the program elsewhere, e.g. with
  `-Wl,-Ttext-segment=0x28000000`. It shows no threads.
* This GDB cannot attach to processes on a real machine: we know of no
  `gdbserver` for IRIX. Nor does it read IRIX core files. Use a GDB that
  runs there, see below.
* Other GDBs: 14.2 printed complete backtraces of our `-O2` code, 15.1 (the
  `gdb-multiarch` of Ubuntu 24.04) stopped halfway, and so does an unpatched
  18.1.

On a real machine, use the GDB 7.6.2 of SGUG-RSE 0.0.7beta (package
`gdb-7.6.2-8.sgug`), which runs on IRIX. On an O2 (R10000) it printed
complete backtraces of our programs at `-O0`, `-O2`, `-Os` and with LTO, read
core files and stopped at C++ exceptions. It lists only the running thread and
cannot attach to a program with several threads. `tdnf install gdb` installs
it on the SGI.

**VS Code** can use that GDB through ssh, with Microsoft's C/C++ extension on
the PC and nothing more on the SGI. In `.vscode/launch.json` (`o2` is the ssh
host; `program` and `cwd` are paths on the SGI):

```json
{
    "version": "0.2.0",
    "configurations": [{
        "name": "O2: run app",
        "type": "cppdbg",
        "request": "launch",
        "MIMode": "gdb",
        "targetArchitecture": "mips",
        "program": "/usr/tmp/app",
        "cwd": "/usr/tmp",
        "pipeTransport": {
            "pipeProgram": "/usr/bin/ssh",
            "pipeArgs": ["o2"],
            "pipeCwd": "${workspaceFolder}",
            "debuggerPath": "/usr/sgug/bin/gdb"
        }
    }]
}
```

* Build with `-g -O0`, copy the program to the SGI and press F5. The sources
  stay on the PC. ssh has to log in without a password. `scp` needs `-O` with
  the old OpenSSH of IRIX.
* To attach, use `"request": "attach"` with `"processId": "1234"`. To read a
  core file, add `"coreDumpPath": "/usr/tmp/core"` to the entry above.
* `std::string` and `std::vector` appear as their internal members, because
  this GDB has no pretty-printers. Watch `(char*)s._M_dataplus._M_p` or
  `v._M_impl._M_start[1]` instead.
* Tested on an O2 (R10000) with VS Code 1.151 and C/C++ 1.36: breakpoints,
  also conditional and in a thread, stepping, variables, registers, pause,
  stop, attach, a crash and a core file.

### Fast code

[doc/compiler-tuning.md](doc/compiler-tuning.md) has GCC flags measured on
real R5000 and R10000 O2s. The short version, for a binary that runs on both:
`-march=mips4 -mtune=r5000 -fno-schedule-insns -O3 -funroll-loops
-mno-shared -flto -ffp-contract=off`, which is 13-17 % faster than
`-O3 -flto` (measured with GCC 15.2). With this release and that set, the
SGUG-RSE packages (zstd, sqlite, Lua, libjpeg-turbo) take about 11 % less
CPU time than SGUG's GCC 9.2 builds on both O2s, Chocolate Doom 21–23 %
less, and the six-program suite on the R10000 7.4 % less. On that suite
it is slightly ahead of MIPSpro 7.4.4m `-O3 -IPA -r10000` (geomean speed
1.086 against 1.073, and 1.072 against 1.058 in a second run)
([doc/compiler-tuning.md](doc/compiler-tuning.md#the-final-configuration-1620-2-against-gcc-92-and-mipspro)). It
also covers what not to use, and a latent GCC defect with indexed FP loads on
MIPS IV (`-mno-lxc1-sxc1`, now the default for n32 and o32). In C++,
`-mno-shared` used to make exceptions 15 % slower, because the unwind tables
got mixed address encodings. This GCC now writes all of them itself
(`-fno-dwarf2-cfi-asm` is the default, `30-…`).

When optimizing for speed, this GCC emits no branch-likely instructions
(`beql`, `bnezl`, ...), whatever the `-mtune` (`28-…`). The R10000 predicts
each one taken and mispredicts every one that is not; without them the
SGUG-RSE packages ran 1–3 % faster on the R10000 and the same on the R5000.
`-mbranch-likely` brings them back, and `-Os` keeps them where the tuning
allows. The loops of atomic operations always use them, also with
`-mno-branch-likely`, because an early R10000 needs them there (`37-…`). The R4000/R4400 has not been timed; in an emulator count, the code
without them executes 0.5–0.8 % more instructions.

LTO links the whole program as one partition: `-flto-partition=one` is the
default (`33-…`). GCC's usual balanced partitioning makes variables shared
between partitions global, assumes that any store may change them, and
reloads them in loops. On the R5000 that cost Chocolate Doom 6–7 % of its
CPU time, and up to 20 % when the reloads touched a fifth page of the
R5000's 4-entry data micro-TLB. sqlite gained 3 %, the other SGUG packages
stayed within 1 %. The price is at link time: one ltrans job (4–8× longer
than a balanced `-flto=8`) with 2–3.4× the memory. `-flto-partition=balanced`
on the link line brings the parallel link back. On the R10000, Doom's
MIPS III build needs 21.0 % less CPU time than GCC 9.2 with one partition
and 15.4 % less with the balanced one
([doc/benchmark-results.md](doc/benchmark-results.md#lto-partitions-and-the-r5000s-micro-tlb-2026-12-1819)).

## Compatibility with IRIX and MIPSpro

GCC code calls IRIX's libraries and links with code from MIPSpro 7.4, the
IRIX system compiler. Tested on an O2 (R10000, IRIX 6.5.22) against MIPSpro
7.4.4m:

| | |
|---|---|
| C calls in both directions (structs, unions, varargs, `_Complex`) | same ABI |
| `long double` | IRIX's pair of doubles (106-bit mantissa, `LDBL_MANT_DIG` 106), arithmetic through libc's `__q_*` as MIPSpro does; `printf("%Lf")`, `strtold`, `sqrtl` and `std::ostream` work (`15-irix-long-double.diff`) |
| struct argument after a zero-width bit-field (`{ double a; int : 0; double b; }`) | passed the MIPSpro way; GCC 12 had changed it (`16-…`) |
| GCC C++ with MIPSpro C++ libraries (`libGLU`, `libtiff`, ... via `libC`/`libCio`) | works: libstdc++'s `__dynamic_cast` is renamed to `__gxx_dynamic_cast`, so IRIX's run-time linker no longer binds one runtime's calls to the other's (`17-…`) |
| C99 library (`round`, `fpclassify`, `<complex.h>`, `<fenv.h>`, `strtof`, ...) | used, for n32 and n64 (`18-…`, `patches/sysroot/`); `sin(x)` with `cos(x)` becomes one call of libm's `__dcis` as with MIPSpro, about twice as fast |
| libstdc++ | every formatted read from an `istream` crashed in GCC 15.2.0-1 (null `ctype` table); fixed (`20-…`). `-lpthread` works (PR 47852), `import std` works (`19-…`, `21-…`) |
| linking | `-lGL` alone links an OpenGL program, as with IRIX `ld` (`22-…`); `-rdynamic` works (`25-…`); `-pthread` works (`26-…`) |
| PGO (`-fprofile-generate`, `-fprofile-use`) | libgcov on IRIX creates missing profile directories and locks a `.gcda` file while it merges counters, as on Linux. In 16.2.0-1 a profile whose directory did not exist was skipped (`profiling:…:Skip`) (`27-…`) |
| `__builtin_clz`/`ctz` (MIPS III/IV have no clz instruction) | libgcc's helpers are straight-line code, not a byte loop: zstd -19 is 1.47× faster (`24-…`) |

Not compatible, by design: C++ class layouts, `new[]`/`delete[]` and
exceptions *between* GCC and MIPSpro C++ objects (two different C++ ABIs:
keep a class hierarchy inside one compiler's code and call across with
`extern "C"` functions), and a GCC exception thrown through a MIPSpro or
libc frame (e.g. from a `qsort` callback; those frames carry no unwind
information). The sysroot is IRIX 6.5.30: its `libc` has 133 TI-RPC/RPCSEC_GSS
functions (`rpcb_*`, `rpc_gss_*`, ...) that 6.5.22 lacks; its `libm`,
`libpthread`, `libC` and `libCio` export the same symbols as 6.5.22's.

## Testing on IRIX

A toolchain is only proven once its output runs on IRIX. `make check` leaves
the test programs and a runner in `tmp/check/`:

```sh
make check
# copy tmp/check/ to the IRIX machine (NFS, ftp, rcp, ...), then on IRIX:
sh run-tests.sh            # prints PASS/FAIL per program, exit status 0 = all passed
```

It runs C (n32, n32 with `-g`, o32), C++ (dynamic and static libstdc++,
o32; an exception unwinds through three frames with destructors), the LTO
programs, and the IRIX compatibility tests in `tests/compat/` (`long double`,
C99 library, sin/cos, iostream input, `import std`, clz/ctz, signals, the
stack-address code that crashed GCC, `-rdynamic` with `dlsym`, `-pthread`
with a per-thread `errno`, a PGO profile written at exit into directories
that libgcov creates, code built with and without branch-likely, 4-byte
vectors passed by value, C++ exceptions in `-mno-shared` programs with and
without LTO, callee-saved registers after a caught exception, byte swaps,
a program linked as one and as two LTO partitions, programs and libraries
with more than 64 KB of GOT, thread-local variables in C and C++, a loop that
goes wrong on an R10000 if GCC puts its multiplications into delay slots, and
atomic operations), and
compares their output with the same sources built for the host or with a
fixed answer.

`make check` also runs GDB on the host: `tests/gdb/ministub.py` interprets a
MIPS program and serves it to GDB, which has to print all of its seven
frames. `tests/gdb/iris-bt.sh` does the same with a program on IRIX in the
iris emulator.

## Repository layout

```
build-cross-irix-gcc.sh     the build: sysroot, binutils, GCC, GDB
config-irix65-n32.inc       versions, triplet, configure options
SHA256SUMS                  checksums of the downloaded sources
files/irix65-dev.tar.xz     IRIX 6.5 sysroot (git LFS, from pdaxrom/irix-gcc)
patches/
  binutils-2.23.2/          01  sgug-rse: IRIX fixes for bfd/readelf
  gcc-16.2.0/               01-04  pdaxrom: IRIX target, N32 default, n64 multilib, libstdc++
                            10  sysroot-relative IRIX specs (relocatable toolchain)
                            11  DWARF 3 default without re-enabling -g0; no location views
                            12  record the return address column (64) in CFI: C++ exceptions
                            13  shared libgcc_s.so.1 (one unwinder for program and libstdc++.so)
                            14  no indexed FP loads/stores for 32-bit pointers (PR 78176)
                            15  long double = IRIX double-double through libc __q_*
                            16  MIPSpro argument passing after zero-width bit-fields
                            17  __gxx_dynamic_cast (MIPSpro libC exports __dynamic_cast)
                            18  C99 library for n32/n64, __c99, sin+cos -> libm __dcis
                            19  libstdc++: link-tested C99 config, -lpthread, fenv/complex
                            20  libstdc++: ctype<char> table (istream crashed)
                            21  libstdc++: import std with an o32 multilib
                            22  link like IRIX ld (-lGL)
                            23  ICE in mips_insn_cost on a stack address byte (upstream bug)
                            24  libgcc clz/ctz helpers without the byte loop
                            25  -rdynamic
                            26  -pthread (libpthread, _SGI_MP_SOURCE)
                            27  libgcov creates profile directories, locks .gcda files
                            28  no branch-likely when optimizing for speed
                            29  4-byte vector arguments sign-extended (upstream bug PR 128957)
                            30  -fno-dwarf2-cfi-asm by default (one address encoding in unwind tables)
                            31  unwinder tracks 67 register columns, not 189 (exceptions 1.68x faster)
                            32  inline __builtin_bswap32/64 without wsbh (MIPS I-IV)
                            33  -flto-partition=one by default (no reloads of shared globals in loops)
                            34  thread_local objects at namespace scope get destroyed (upstream bug)
                            35  thread_local memory is freed after the C++ destructors
                            36  no mult/div in delay slots or before labels (R10000 erratum)
                            37  -mfix-r10000 by default (ll/sc loops of early R10000s)
  gdb-18.1/                 01  accept mips-sgi-irix6 as a remote target
                            02  callee-saved registers in backtraces (upstream bug since GDB 15)
  sysroot/                  01-02  IRIX headers for GCC: restrict, C99 macros, fenv/complex, _Exit
                            03  signal handlers under C23
  gmp-6.2.1/, isl-0.24/     pdaxrom: build fixes for current host compilers
scripts/
  check.sh                  host-side tests + IRIX test runner
  package.sh                tarball + .deb into deploy/, relocation test
  env.sh                    installed as <prefix>/env.sh
tests/                      test programs (C, C++, LTO, PR 78176, compat/, gdb/)
doc/                        compiler flag tuning measured on real O2s, with the data;
                            analysis of GOT, thread_local and debugger problems
deploy/                     built packages (git-ignored except README.md)
Dockerfile                  clean Ubuntu 22.04 build environment (not tested yet)
```

## Credits

* IRIX GCC port: [pdaxrom/irix-gcc](https://github.com/pdaxrom/irix-gcc)
  (GCC patches, IRIX 6.5 sysroot).
* binutils IRIX fixes: [sgug-rse](https://github.com/sgidevnet/sgug-rse).
* GCC, binutils and GDB: the GNU Project. GPL-3.0-or-later; the IRIX headers and
  libraries in the sysroot are SGI's.
