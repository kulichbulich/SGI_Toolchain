# IRIX 6.5 cross toolchain — GCC 16.2.0 with LTO (Linux x86_64)

Prebuilt from SGI_Toolchain. This file is also the `README.md` at the root of
the installed toolchain.

| file | |
|---|---|
| `irix-gcc-16.2.0-n32-linux-x86_64.tar.xz` | relocatable tarball for any distribution with glibc 2.38 or newer |
| `irix-gcc-n32_16.2.0-3_amd64.deb` | Debian/Ubuntu package, installs into `/opt/irix-gcc-16.2.0-n32` |
| `SHA256SUMS` | checksums of both |

New in 16.2.0-3: GDB 18.1, the fixes for C++ `thread_local` destructors, and two
fixes for the R10000 (multiplications in delay slots, `ll`/`sc` loops). Programs
for an R10000 that were built with an older release should be built again, and
`libstdc++.so.6` and `libgcc_s.so.1` replaced on the IRIX machine.

Contents: GCC 16.2.0 (C, C++, LTO), binutils 2.23.2 and GDB 18.1 (for remote
targets) for `mips-sgi-irix6n32`, libstdc++/libgcc_s/libatomic for the n32, o32 and n64 ABIs, and the
IRIX 6.5 headers and libraries in `sysroot/`. The host programs need glibc and
zlib only (the `.deb` records the exact glibc version).

## Install

```sh
sha256sum -c SHA256SUMS

# tarball
tar xJf irix-gcc-16.2.0-n32-linux-x86_64.tar.xz -C ~/opt
. ~/opt/irix-gcc-16.2.0-n32/env.sh        # bash/zsh: bin/ on PATH, sets IRIX_SYSROOT

# or the .deb (adds /opt/irix-gcc-16.2.0-n32/bin to PATH via /etc/profile.d)
sudo apt install ./irix-gcc-n32_16.2.0-3_amd64.deb
```

## Use

```sh
mips-sgi-irix6n32-gcc -O2 hello.c -o hello                       # n32, mips3
mips-sgi-irix6n32-g++ -O2 -static-libstdc++ -static-libgcc app.cpp -o app
mips-sgi-irix6n32-gcc -O2 -flto -c a.c && mips-sgi-irix6n32-gcc-ar rcs liba.a a.o
mips-sgi-irix6n32-gcc -O2 -flto main.c -L. -la -o app             # LTO through the archive
mips-sgi-irix6n32-gcc -O2 glapp.c -lGL -o glapp                  # -lGL alone, as with IRIX ld
```

* Build archives of LTO objects with `mips-sgi-irix6n32-gcc-ar`, not `ar`.
* A dynamically linked C++ program needs `libstdc++.so.6` and
  `libgcc_s.so.1` on IRIX: copy both from `mips-sgi-irix6n32/lib32/` and set
  `LD_LIBRARYN32_PATH`, or link with `-static-libstdc++ -static-libgcc`.
  A C program needs neither, unless it links a shared library that this GCC
  built.
* `-mips4` code does not run on R4x00 CPUs (Indy R4400); the default `-mips3`
  runs everywhere.
* `-g` emits DWARF 3, which IRIX `dbx` 7.3.6 does not read. Debug from Linux
  with `mips-sgi-irix6n32-gdb` and a GDB stub such as the iris emulator's;
  `set mips abi n64` before `target remote`, because the registers are 64 bits
  wide.
* `__thread` and `thread_local` work, in programs and in shared libraries.
* An LTO *shared library* with more than about 16,000 exported symbols needs
  `-mxgot` (or `-flto-partition=balanced` on the link line); otherwise the
  link ends with `relocation truncated to fit: R_MIPS_GOT_DISP`.
* C defaults to `-std=gnu23`, where `bool` is a keyword and the sysroot's
  `curses.h` fails; use `-std=gnu17` for such code.
  * Signal handlers work under C23: the sysroot declares them `void (*)(int)`
    there.
* `-rdynamic` exports the program's functions to `dlsym`, as on Linux.
* Use `-pthread` for threaded code: it links `libpthread` and makes `errno`
  per-thread (`_SGI_MP_SOURCE`); `-lpthread` alone does only the first, and
  then a thread switch loses an `errno` the program set itself
  (`errno = 0` before `strtol`).

## Compatibility with IRIX and MIPSpro

* `long double` is IRIX's pair of doubles (`LDBL_MANT_DIG` 106), computed by
  the libc routines MIPSpro calls, so `printf("%Lf")`, `strtold` and libm's
  `*l` functions work and values pass to and from MIPSpro code.
* C calls in both directions, including structs with zero-width bit-fields,
  follow the MIPSpro 7.4 ABI.
* The C99 library is used for n32 and n64 (`__c99` is predefined, as with
  MIPSpro `-c99`); a `sin`/`cos` pair becomes one libm `__dcis` call. o32 has
  no C99 library.
* GCC C++ programs can load MIPSpro C++ libraries (`libC`/`libCio`): the
  GCC `__dynamic_cast` is named `__gxx_dynamic_cast`. C++ objects, `new[]` and
  exceptions do not cross between the two C++ compilers; call across with
  `extern "C"` functions.
* A C++ exception cannot pass through MIPSpro or libc frames (e.g. a `qsort`
  callback): they have no unwind information.
* `import std` works: `g++ -std=c++23 -fmodules --compile-std-module`.
* The sysroot is from IRIX 6.5.30; against 6.5.22 only its TI-RPC functions
  (`rpcb_*`, `rpc_gss_*`) are missing.
