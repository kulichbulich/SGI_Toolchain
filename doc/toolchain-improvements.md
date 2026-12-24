# Large GOTs, thread-local storage and debugging: analysis and improvements

In December 2026 a
[thread on the IRIX Network forums](https://forums.irixnet.org/thread-5027.html)
listed problems that GCC is said to have on IRIX. This document compares those
claims with tests of this toolchain (GCC 16.2.0, binutils 2.23.2). It explains
what was broken and how it was fixed, and lists what is still open.

All tests were run on 2026-12-24 on IRIX 6.5.22m, on a real O2 (R10000, 195 MHz)
and in the iris emulator (Indy, R4400). An O2 with an R5000 has not run the new
tests yet. The fixes are in this source tree, but the released 16.2.0-2 packages
do not contain them.

## Summary

- **Large GOTs work**, in programs and in shared libraries. One case needs an
  extra flag: a shared library built with LTO that uses more than about 16,000
  global symbols.
- **Thread-local variables worked in C but not in C++.** Destructors of
  `thread_local` objects either never ran, or ran on memory that had already
  been freed. Two patches fix this.
- **A debugger for real machines exists already:** GDB 7.6.2 from the SGUG-RSE
  distribution runs on IRIX and shows complete call stacks of programs built
  with this toolchain, including the released 16.2.0-2.
- **Debugging from a Linux host did not work reliably.** The toolchain now
  includes GDB 18.1 with two patches, which shows complete call stacks of
  programs running on IRIX in the emulator.
- **Threads are the largest remaining gap.** Neither GDB can list the threads
  of a program. IRIX's own `dbx` can, but it does not show our function names.

## The claims and what we found

The claims are paraphrased from posts #4, #6 and #8 of the thread.

| Claim | Finding |
| --- | --- |
| LTO on IRIX runs into the GOT limit; the linker has to be changed or replaced | Not for programs: LTO makes their GOT much smaller. True for very large LTO shared libraries, which need a flag. See [Large GOTs](#large-gots). |
| No thread-local storage | IRIX offers none that GCC could use, so GCC emulates it. That worked in C and was broken in C++; now fixed. See [Thread-local storage](#thread-local-storage). |
| No working GDB: no stack traces, no threads | Not true for stack traces: SGUG-RSE's GDB 7.6.2 prints them on IRIX. Largely true for threads: it stops in them, but cannot list them. See [Debugging](#debugging). |
| No atomic operations | Not the case. GCC emits `ll`/`sc` for 32-bit and `lld`/`scd` for 64-bit operations, and the toolchain ships `libatomic`. |
| The C++ ABI is a problem | True when GCC and MIPSpro C++ objects are mixed. The two ABIs differ by design, so C++ classes and exceptions must stay within one compiler's code. GCC C++ on its own works, also next to MIPSpro C++ libraries. |
| Functions returning structures behave oddly in C | No failure in calls between GCC and MIPSpro code in either direction. We found one difference in *passing* structures (zero-width bit-fields), fixed earlier by patch 16. |
| Poor MIPS IV code | It used to crash: indexed floating-point loads could fault in n32 code (fixed by patch 14). It is now level with MIPSpro on an R10000: 1.086 against 1.073 in our [synthetic suite](benchmark-results.md), where 1.000 is MIPSpro with `-r5000`. |

## Large GOTs

The global offset table (GOT) holds the addresses of global variables and
functions. Position-independent code, which is the normal case on IRIX, reads
them through a register with a 16-bit offset. One GOT can therefore cover 64 KB,
or about 16,000 symbols in n32. When a program needs more, GNU `ld` creates
several GOTs, and IRIX's run-time linker `rld` has to fill all of them.

The test uses 24,576 global variables in four object files, each variable with
its own value, so that a wrong GOT entry shows up as a wrong result.

| Build | GOT size (bytes) | Result on IRIX |
| --- | --- | --- |
| Program | 295,196 | passes |
| Program, `-mxgot` | 196,832 | passes |
| Program, `-flto` | 104 | passes |
| Shared library | 295,140 | passes |
| Shared library, `-flto -mxgot` | 196,752 | passes |
| Shared library, `-flto -flto-partition=balanced` | 295,140 | passes |
| Shared library, `-flto` | – | **does not link**: `relocation truncated to fit: R_MIPS_GOT_DISP` |

So `ld` and `rld` work together correctly, and no patch was needed.

**Why the last case fails.** `ld` can give each object file its own GOT, but it
cannot split the GOT of a single object. This toolchain compiles an LTO link as
one unit by default (patch 33, because it makes programs faster), so `ld` sees a
single object. In a program this does no harm: its variables are not visible
outside, so they need no GOT entries. A library has to keep an entry for every
exported symbol it uses. In a test with one source file, 16,000 symbols still
linked and 16,500 did not.

**What to do.** Add one of these flags when linking such a library:

- `-mxgot` always works. Each access through the GOT takes two more
  instructions.
- `-flto-partition=balanced` splits the link into several units again. It works
  as long as no single unit needs more than 64 KB of GOT.

## Thread-local storage

`__thread` and `thread_local` variables go through libgcc's emulation: each
access calls a function that finds the calling thread's copy. In C this passed
all tests: several threads, aligned variables, variables in shared libraries,
n32 and o32.

In C++, objects with destructors were broken in two ways.

**1. Destructors of namespace-scope objects never ran.**

```cpp
thread_local std::string name;      // never destroyed when the thread ended
```

IRIX has no `__cxa_atexit`. For such systems GCC leaves the destruction of
global objects to a function that runs at program exit, and that function
ignores thread-local objects. This is a GCC bug, not an IRIX one: it can be
reproduced on x86 Linux with `g++ -fno-use-cxa-atexit`.

*Fix:* `34-thread-local-dtor-no-cxa-atexit.diff` registers these destructors to
run at thread exit, as on Linux.

**2. The other destructors ran too late.** When a thread ends, libstdc++ runs
the C++ destructors, and libgcc frees the memory of the thread's variables. The
order of the two is unspecified, and on IRIX libgcc came first. The destructors
then worked on freed memory and read wrong values; our extended test ended with
a bus error.

*Fix:* `35-emutls-destroy-after-cxx-dtors.diff` makes libgcc wait for one more
round of thread cleanup. LLVM's emulation solves the problem in the same way.

The released 16.2.0-2 toolchain fails both C++ tests, on the O2 and in the
emulator. With the patches they pass on both.

**What an access costs.** Measured on the O2 (R10000, 195 MHz, `-O2`), without
the time of the surrounding function call:

| One access to | Time |
| --- | --- |
| a global variable | 15 ns |
| `pthread_getspecific` | 141 ns |
| a `__thread` variable | 236 ns |
| a `thread_local` object with a constructor and destructor | 487 ns |

Within a function GCC looks up a `__thread` variable once, so using it in a loop
costs hardly anything extra. In hot code that accesses such a variable from many
small functions, look it up once and pass a pointer to it.

## Debugging

The test program calls through seven functions chosen to be hard for a
debugger: a stack frame larger than 32 KB, `alloca`, a call through a pointer,
and a function that saves many registers. A usable debugger has to show all
seven.

| Debugger | Result |
| --- | --- |
| **GDB 7.6.2 of SGUG-RSE, running on IRIX** | **All 7** at `-O0`, `-O2`, `-Os` and with LTO, on the O2. |
| IRIX `dbx` 7.3.3 and 7.3.6 | Reports `*STRIPPED*` for DWARF 3, the default. Recognises DWARF 2, but does not find the functions. |
| GDB 5.3, running on IRIX | Cannot read DWARF 3. With DWARF 2 it loses the stack at the large frame (`-O0`) or crashes (`-O2`). |
| GDB 14.2, from Linux | Complete at `-O2` and with LTO. Stopped at `-O0` because of the damaged startup files (see below); not repeated since they were fixed. |
| GDB 15.1, from Linux (`gdb-multiarch` in Ubuntu 24.04) | Stops after 4 of 7 functions at `-O2`, `-Os` and with LTO. |
| GDB 18.1 without the register patch, from Linux | Stops early like 15.1. |
| **GDB 18.1 of this toolchain, from Linux** | **All 7** at `-O0`, `-O2`, `-Os` and with LTO. |

### On a real machine

GDB 7.6.2 is the package `gdb-7.6.2-8.sgug` of SGUG-RSE 0.0.7beta. We tried it
on the O2 with programs built by this toolchain:

| Task | Result |
| --- | --- |
| Breakpoints and call stacks, DWARF 2, 3 and 4 | work |
| Programs built with the released 16.2.0-2 | work at `-O0` and `-O2` |
| C++: `catch throw`, call stack through the exception | works |
| Core file of a crashed program | works |
| Attaching to a running program | works for a program with one thread |
| Attaching to a program with several threads | fails in all four attempts: `couldn't save held signals` |
| Breakpoint and call stack inside a thread | work |
| `info threads` | shows only the thread that is running |

VS Code can drive this GDB through ssh; the README's
[Debugging section](../README.md#debugging) has the configuration.

For threads, `dbx` helps out: `showthread all` lists every thread of a program
built with this toolchain and what it is waiting for, such as a mutex.

### From a Linux host

Four separate problems stood in the way:

- **GDB rejects IRIX as a target** since version 7.9. Its generic MIPS support
  is enough for remote debugging, so `gdb-18.1/01-irix6-target.diff` only
  enables the target.
- **GDB 15 and later lose saved registers on MIPS.** For a register that a
  function does not mention in its debug info, GDB takes the CPU's current value
  instead of the caller's. The backtrace ends at the first function that
  addresses its frame through such a register, for example after `alloca`. This
  is a GDB bug; `gdb-18.1/02-mips-unwind-same-value.diff` fixes it.
- **SGI's startup files `crt1.o` and `crtn.o` contain damaged debug
  information**, which made GDB give up on programs built with `-O0`. The build
  now removes it.
- **GCC did not record where the return address is saved.** Patch 12 had
  already fixed this for C++ exceptions, and GDB needs it too. A toolchain
  without that patch gets a backtrace of one function.

This GDB talks to the emulator, not to a process, so some limits remain. They
are described with the setup in the README's
[Debugging section](../README.md#debugging).

## Test results

`make check` runs the tests that work on Linux and builds the programs for IRIX.
It includes a small MIPS interpreter, so GDB's backtraces are checked without an
emulator.

| Toolchain | Checks on Linux | Tests on IRIX |
| --- | --- | --- |
| Released 16.2.0-2 | 147 pass, 7 fail | 44 pass, 2 fail |
| With the changes described here | 154 pass | 46 pass |

All failures of the released toolchain are in tests that are new.

The 46 tests pass on the O2 and in the emulator. On the O2 we also ran nine
tests that use threads, exceptions or a large GOT 20 times each, without a
failure. For the released toolchain, the full set ran in the emulator; on the
O2 we repeated the two failing tests, and they fail there too.

## What to improve next

Ordered by value against effort. "Small" is a test run or a contained change;
"large" is a project of its own. The effort is an estimate.

| # | Step | Effort | Why |
| --- | --- | --- | --- |
| 1 | Run the IRIX tests on an O2 with an R5000 | small | The 12 new test programs have run on an R10000 and an emulated R4400 only. |
| 2 | Publish a new release | small | The released packages still have the C++ `thread_local` bugs. GDB adds 9 MB to the tarball and 5 MB to the `.deb`. |
| 3 | Add `gettext-0.22.tar.gz` to the list of source archives | small | GCC's own script downloads it during the build, so a build without network access fails, although the README promises offline builds. |
| 4 | Report three bugs upstream: patches 34 and 35 to GCC, the register patch to GDB | small | They affect more than IRIX. Check first whether the current development versions still have them. |
| 5 | Make large LTO libraries link without a flag | medium | The compiler could go back to several units when it builds a shared library. First measure what a single unit gains in libraries; so far it was measured only in programs. |
| 6 | Write a small debug server for IRIX, with threads | large | GDB 7.6.2 already works from a PC, also in VS Code, but without threads. A server would add them, with GDB 18.1 on the PC. The thread list is feasible: IRIX's `/proc` shows only threads the kernel knows about (2 of 5 in our test, both in system calls), but `libpthread` exports a description of its thread table, `__pt_lib_info`, which `dbx` refers to as well. |
| 7 | Find out why `dbx` does not see functions in DWARF 2 programs | medium | Less urgent now that GDB works. `dbx` does show functions and line numbers in IRIX's own `libc`, so the cause is probably in our debug info. |

Two changes in the iris emulator would also make debugging easier. If its GDB
stub described the program counter as a plain 64-bit number, `set mips abi n64`
would no longer be needed; we confirmed this with our own test stub. And if
`detach` resumed the CPU, the machine would not stay stopped afterwards.
