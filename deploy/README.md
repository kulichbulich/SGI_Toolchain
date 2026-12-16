# IRIX 6.5 cross toolchain — GCC 15.2.0 with LTO (Linux x86_64)

Prebuilt from SGI_Toolchain. This file is also the `README.md` at the root of
the installed toolchain.

| file | |
|---|---|
| `irix-gcc-15.2.0-n32-linux-x86_64.tar.xz` | relocatable tarball, unpack anywhere |
| `irix-gcc-n32_15.2.0-1_amd64.deb` | Debian/Ubuntu package, installs into `/opt/irix-gcc-15.2.0-n32` |
| `SHA256SUMS` | checksums of both |

Contents: GCC 15.2.0 (C, C++, LTO) and binutils 2.23.2 for
`mips-sgi-irix6n32`, libstdc++/libgcc_s/libatomic for the n32, o32 and n64 ABIs, and the
IRIX 6.5 headers and libraries in `sysroot/`. The host programs need glibc and
zlib only (the `.deb` records the exact glibc version).

## Install

```sh
sha256sum -c SHA256SUMS

# tarball
tar xJf irix-gcc-15.2.0-n32-linux-x86_64.tar.xz -C ~/opt
. ~/opt/irix-gcc-15.2.0-n32/env.sh        # bash/zsh: bin/ on PATH, sets IRIX_SYSROOT

# or the .deb (adds /opt/irix-gcc-15.2.0-n32/bin to PATH via /etc/profile.d)
sudo apt install ./irix-gcc-n32_15.2.0-1_amd64.deb
```

## Use

```sh
mips-sgi-irix6n32-gcc -O2 hello.c -o hello                       # n32, mips3
mips-sgi-irix6n32-g++ -O2 -static-libstdc++ -static-libgcc app.cpp -o app
mips-sgi-irix6n32-gcc -O2 -flto -c a.c && mips-sgi-irix6n32-gcc-ar rcs liba.a a.o
mips-sgi-irix6n32-gcc -O2 -flto main.c -L. -la -o app             # LTO through the archive
```

* Build archives of LTO objects with `mips-sgi-irix6n32-gcc-ar`, not `ar`.
* A dynamically linked C++ program needs `libstdc++.so.6` and
  `libgcc_s.so.1` on IRIX: copy both from `mips-sgi-irix6n32/lib32/` and set
  `LD_LIBRARYN32_PATH`, or link with `-static-libstdc++ -static-libgcc`.
  Plain C programs need neither.
* `-mips4` code does not run on R4x00 CPUs (Indy R4400); the default `-mips3`
  runs everywhere.
* `-g` emits DWARF 3 for IRIX `dbx`; on Linux debug with `gdb-multiarch`.
