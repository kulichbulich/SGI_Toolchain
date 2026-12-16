# CLAUDE.md — SGI_Toolchain

GCC 15.2.0 + binutils 2.23.2 cross toolchain for IRIX 6.5 (`mips-sgi-irix6n32`)
with working LTO, built from source and packaged for Linux. README.md is the
user documentation; this file is the working notes.

## Commands

```sh
make                 # build -> tmp/install/irix-gcc-15.2.0-n32 (JOBS=8 default; never more than 8)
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
* binutils 2.23.2 instead of 2.20.1: GCC needs ld >= 2.21 for the LTO linker
  plugin; 2.20.1 gives fat objects, collect2, and no LTO inside `.a`.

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
