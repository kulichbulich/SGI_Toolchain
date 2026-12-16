# SGI_Toolchain — GCC 15 cross compiler for IRIX 6.5, with LTO

A Linux-hosted cross toolchain for SGI machines running IRIX 6.5 (Indy,
Indigo2, O2, Octane, ...):

| | |
|---|---|
| target | `mips-sgi-irix6n32` — MIPS, big-endian, **N32** ABI by default |
| compiler | GCC 15.2.0: C, C++ (with libstdc++), **LTO** with the linker plugin |
| binutils | GNU binutils 2.23.2 (`as`, `ld` with plugin support, `gcc-ar`/`gcc-nm`/`gcc-ranlib`) |
| ABIs | n32 (default, `-mips3`), o32 (`-mabi=32`, `-mips2`), n64 (`-mabi=64`, `-mips4`) |
| sysroot | IRIX 6.5 headers and libraries, shipped inside the toolchain |
| host | x86_64 Linux (aarch64 builds from source too) |

It follows [pdaxrom/irix-gcc](https://github.com/pdaxrom/irix-gcc), which
brings IRIX support back to current GCC; its GCC patches and sysroot are used
here unchanged. What this repository adds:

* **Working LTO.** pdaxrom's binutils 2.20.1 is older than the 2.21 GCC needs
  for a linker plugin, so `-flto` silently fell back to fat objects through
  `collect2`, which never looks inside `.a` archives. With binutils 2.23.2
  (the version sgug-rse uses for IRIX) objects are slim, functions are inlined
  across translation units, and LTO reaches into static libraries built with
  `gcc-ar`.
* **libstdc++ builds with the newer assembler** (see
  `patches/gcc-15.2.0/11-irix-debug-defaults.diff`): a driver spec re-enabled
  debug info after `-g0`, which made gas 2.23.2 reject a libstdc++ source.
  `-g0` now means no debug info again.
* **C++ exceptions work.** The IRIX port uses DWARF column 64 for the return
  address, but GCC never recorded that column when a prologue saved `$31`,
  so every unwind read a stale return address and a `throw` crashed or ended
  in `std::terminate` (also with pdaxrom's toolchain)
  (`12-irix-return-column-cfi.diff`). There is also a shared `libgcc_s.so.1`
  again, so an exception thrown inside `libstdc++.so` reaches the program
  (`13-irix-shared-libgcc.diff`).
* **Relocatable.** The sysroot sits inside the toolchain and the IRIX specs
  find `crt1.o`, `crtn.o` and `/usr/lib32/mips3` through the driver's sysroot
  (`patches/gcc-15.2.0/10-irix-relocatable-sysroot.diff`). Unpack the
  toolchain anywhere; nothing refers to the directory it was built in.
* **Packages and tests.** `make package` produces a tarball and a `.deb`, and
  `make check` builds test programs for every ABI and a script that runs them
  on IRIX. All of them pass on IRIX 6.5 (Indy, R4400, in the iris emulator).

## Install a prebuilt package

`deploy/` holds the packages (after `make package`):

```sh
# Any distribution: unpack anywhere
tar xJf irix-gcc-15.2.0-n32-linux-x86_64.tar.xz -C ~/opt
. ~/opt/irix-gcc-15.2.0-n32/env.sh          # puts bin/ on PATH

# Debian / Ubuntu: installs into /opt/irix-gcc-15.2.0-n32
sudo apt install ./irix-gcc-n32_15.2.0-1_amd64.deb
```

The `.deb` lists the glibc it needs; it is built on Ubuntu 24.04. For older
distributions build from source, or use the `Dockerfile` (Ubuntu 22.04).

## Build from source

Requirements: a Linux host with GCC (C and C++), make, patch, tar, xz, bzip2,
wget or curl, and `git lfs` to fetch the sysroot. About 8 GB of disk under
`tmp/`; roughly 10 minutes with 8 jobs on a current desktop CPU.

```sh
sudo apt install build-essential bison flex texinfo file wget xz-utils bzip2 patch zlib1g-dev git-lfs
git lfs install
git clone <this repository> SGI_Toolchain && cd SGI_Toolchain
git lfs pull                 # files/irix65-dev.tar.xz (the sysroot)

make                         # -> tmp/install/irix-gcc-15.2.0-n32
make check                   # host-side checks, IRIX test binaries in tmp/check
make package                 # -> deploy/*.tar.xz, deploy/*.deb, deploy/SHA256SUMS
```

`make` downloads GCC, binutils and GCC's prerequisites (GMP, MPFR, MPC, ISL)
into `tmp/downloads` and checks them against `SHA256SUMS`. Put the tarballs
there yourself to build offline.

| variable | default | |
|---|---|---|
| `JOBS` | `8` | parallel make jobs |
| `PREFIX` | `tmp/install/irix-gcc-15.2.0-n32` | install directory |
| `WORK` | `tmp` | downloads, sources, build trees |
| `CONFIG` | `config-irix65-n32.inc` | versions and configure options |

Each stage leaves a stamp in `tmp/stamps`; an interrupted `make` continues
where it stopped. `make clean` removes build trees and stamps, `make
distclean` all of `tmp/`.

## Use

```sh
. tmp/install/irix-gcc-15.2.0-n32/env.sh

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
`/usr/sgug/lib32`). Plain C programs need neither library.

### Notes on the target

* `-mips3` is the default for n32 and runs on every IRIX 6.5 machine
  (R4000 and later). `-mips4` binaries need an R5000/R8000/R10000 or newer;
  they do not run on an R4400 Indy.
* n64 binaries need a 64-bit IRIX kernel (not the Indy).
* `-g` produces DWARF 3, which IRIX `dbx` reads. On the host use
  `gdb-multiarch`.
* The IRIX headers declare the C99 additions (`round`, `trunc`, ... and, in
  strict `-std=c99`/`-std=c11` modes, also `snprintf`) only when `__c99` is
  defined, as MIPSpro `-c99` does. The functions are in `libc`/`libm`; add
  `-D__c99` (the IRIX headers compile cleanly with it) or declare them
  yourself.

## Testing on IRIX

A toolchain is only proven once its output runs on IRIX. `make check` leaves
the test programs and a runner in `tmp/check/`:

```sh
make check
# copy tmp/check/ to the IRIX machine (NFS, ftp, rcp, ...), then on IRIX:
sh run-tests.sh            # prints PASS/FAIL per program, exit status 0 = all passed
```

It runs C (n32, n32 with `-g`, o32), C++ (dynamic and static libstdc++,
o32; an exception unwinds through three frames with destructors), and the
LTO programs, and compares their output with the same sources built for the
host.

## Repository layout

```
build-cross-irix-gcc.sh     the build: sysroot, binutils, GCC
config-irix65-n32.inc       versions, triplet, configure options
SHA256SUMS                  checksums of the downloaded sources
files/irix65-dev.tar.xz     IRIX 6.5 sysroot (git LFS, from pdaxrom/irix-gcc)
patches/
  binutils-2.23.2/          01  sgug-rse: IRIX fixes for bfd/readelf
  gcc-15.2.0/               01-04  pdaxrom: IRIX target, N32 default, n64 multilib, libstdc++
                            10  sysroot-relative IRIX specs (relocatable toolchain)
                            11  DWARF 3 default without re-enabling -g0; no location views
                            12  record the return address column (64) in CFI: C++ exceptions
                            13  shared libgcc_s.so.1 (one unwinder for program and libstdc++.so)
  gmp-6.2.1/, isl-0.24/     pdaxrom: build fixes for current host compilers
scripts/
  check.sh                  host-side tests + IRIX test runner
  package.sh                tarball + .deb into deploy/, relocation test
  env.sh                    installed as <prefix>/env.sh
tests/                      test programs (C, C++, LTO)
deploy/                     built packages (git-ignored except README.md)
Dockerfile                  clean Ubuntu 22.04 build environment (not tested yet)
```

## Credits

* IRIX GCC port: [pdaxrom/irix-gcc](https://github.com/pdaxrom/irix-gcc)
  (GCC patches, IRIX 6.5 sysroot).
* binutils IRIX fixes: [sgug-rse](https://github.com/sgidevnet/sgug-rse).
* GCC and binutils: the GNU Project. GPL-3.0-or-later; the IRIX headers and
  libraries in the sysroot are SGI's.
