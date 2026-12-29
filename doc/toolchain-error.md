# Wrong results on the R10000: multiplications in delay slots

Found on 2026-12-29 on an O2 with an R10000 (revision 2.7, IRIX 6.5.22m).
**Status: fixed in this repository** by
`patches/gcc-16.2.0/36-irix-mult-div-placement.diff` ([the fix](#the-fix)). It
is in the packages from 16.2.0-3 on; 16.2.0-2 and older still have the problem.

## Summary

- **A program built with GCC can continue at a wrong place after an interrupt**,
  if it runs on an R10000. It happens seldom, and not at
  the same point in every run. The result is a wrong number or, in principle, a crash.
- **The fault is in the IRIX kernel**, in its workaround for an erratum of the
  R10000. GCC provokes it by putting `mult` into the delay slots of branches.
  MIPSpro's assembler has two rules against that.
- **The R5000 and the R4400 do not have the problem.** The kernel uses the
  workaround only on the R10000.
- **The fix is in GCC:** for IRIX it no longer puts a multiplication or division
  into a delay slot or directly before a label.
- **With an older toolchain**, compile the affected file with
  `-fno-delayed-branch`.

## How it showed

A test of our SDL port draws 2000 random triangles with the old and with the new
code and compares the pixels. There was no difference on an O2 with an R5000 and
in the emulator (R4400). On the R10000 two or three triangles differed, each in
exactly one pixel, and other triangles in the next run.

One of them, drawn 250 times, was wrong 45 to 57 times. The pixel came from
outside of the texture: the coordinate had not been divided by the texture's
size. The loop looks like this (shortened):

```asm
14f4:   bne   t3,t9,1438      # A: another branch, not on the way of this pixel
14f8:   mult  t2,a5           #    its delay slot
14fc:   div   zero,a5,a4      # B: a5 % a4
1500:   teq   a4,zero,7
1504:   mfhi  a5
        ...
1584:   bnez  t9,1438         # C: not taken
1588:   mult  t2,a5           #    the same product as in A
        ...
15a4:   bnez  a5,14fc         # to B
```

## What the kernel does

The R10000 has an erratum with `mfhi` and `mflo` after an interrupt. We found no
public description of it, but the kernel has a workaround: `init_mfhi_war`
prepares it, and the interrupt entry (`intrnorm`) uses it if the processor is an
R10000. What it does, read from the machine code in `/unix`:

1. It takes the instruction **in front of** the place where the program was
   interrupted. If that is not `mult`, `div` or one of their relatives, it does
   nothing.
2. It runs this instruction again and compares the result with LO. If they
   differ, it does nothing.
3. If they are equal, it concludes that the program has just executed the
   instruction, and moves the return address back by 4 bytes, so that the
   program executes it again.
4. If the instruction before that one is a branch, the `mult` is in its delay
   slot. Then the return address goes back by 8 bytes, to the branch.

Step 3 is a guess, and it can be wrong. In the loop above the program executes
the `mult` at C, jumps to B, and is interrupted there. That is likely, because a
division takes 35 cycles. In front of B is the `mult` of A, with the same
product. The kernel takes it for the one just executed and returns to the branch
at A. Its condition is true, so the program goes to 1438 and never divides.

## The proof

`war` is a small program with only this pattern. It counts how often it arrives
at a label that nothing can jump to:

```asm
5:      bne   $12,$0,9f       # never executed: nothing jumps here
        mult  $5,$6
2:      div   $0,$7,$8        # the loop enters here
        mfhi  $3
        addiu $4,$4,-1
        bnez  $4,1f
        nop
        jr    $31
        nop
1:      mult  $5,$6           # the same product
        nop
        nop
        b     2b
        nop
9:      b     2b              # impossible
        addiu $2,$2,1         # counts
```

| `war` on the R10000, 6 seconds each | Impossible jumps |
| --- | ---: |
| as above | 67 |
| the `mult` in the delay slot multiplies other numbers | 0 |
| an `addu` in the delay slot | 0 |
| no `mult` before the jump | 0 |

And the triangle, with changes to the code of the loop:

| Change | Wrong |
| --- | ---: |
| none | 17 of 100 |
| no `mult` in the delay slot of A | 0 of 80 |
| no `mult` in the delay slot of C | 0 of 80 |
| no `mult` in another delay slot of the loop | 17 of 80 |
| the file compiled with `-fno-delayed-branch` | 0 of 150 |

## Which programs have the pattern

Three things have to come together: a branch with a `mult` or `div` in its delay
slot, a jump to the instruction behind it, and the same value in LO. GCC makes
this easy, because it copies one `mult` into several delay slots. In a
small test it did so at `-O1`, `-O2` and `-Os`; `-O0` and the assembler did not.

| File | `mult`, `div` | in delay slots | with a jump target behind |
| --- | ---: | ---: | ---: |
| `libgcc_s.so.1` | 166 | 8 | 2 |
| `libstdc++.so.6.0.36` | 727 | 46 | 8 |
| Doom | 4833 | 274 | 11 |
| OpenTyrian | 9871 | 330 | 16 |
| Quake 2 (`quake2.fn4`) | 1117 | 58 | 12 |
| SQLite (`speedtest1`) | 961 | 33 | 6 |
| zstd | 1253 | 16 | 1 |
| our library's `bench`, MIPSpro 7.4.4m | 134 | 0 | 0 |
| IRIX `libX11.so.1` | 423 | 0 | 0 |
| IRIX `libc.so.1` | 342 | 1 | 0 |

The last column counts places where the first two conditions are met. Whether LO
can hold the same value there was not examined, so most of them are probably
harmless. We know of no wrong result other than the one in SDL.

## MIPSpro knows the problem

The assembler of MIPSpro 7.4.4m (`/usr/lib32/cmplrs/asm`) contains these two
messages:

> shouldn't put mult/div in branch delay slot (R10K bug)
>
> shouldn't have mult/div as last instruction in bb (R10K bug)

"bb" is a basic block: a piece of code that is entered only at its start and left
only at its end. The first rule excludes the error described above. The second
one covers a `mult` directly in front of a label: the kernel compares only LO, so
after a jump to the label it could execute that `mult` again and change HI.

## The fix

Patch 36 gives GCC the same two rules. It switches them on in `iris6.h` with
`TARGET_ISOLATE_MULT_DIV`, for every `-march`, `-mtune` and ABI, because MIPS III
code runs on the R10000 too.

1. `can_delay` in `mips.md` decides what may go into a delay slot. A `mult`,
   `div` or `madd` that leaves its result in HI and LO no longer may.
2. If such an instruction comes directly before a label, GCC puts a `nop` between
   them.

Step 4 of the kernel's workaround then never applies, and step 3 only repeats an
instruction that was really executed. The patch also closes a gap in the other
direction: after a taken branch with a `mult` in its delay slot, the kernel looks
at the wrong place, and the original erratum is not worked around.

The target libraries before and after the patch:

| Library | in delay slots | before a jump target | size of the code |
| --- | ---: | ---: | ---: |
| `libgcc_s.so.1` (n32) | 8 → 0 | 4 → 0 | +48 bytes |
| `libstdc++.so.6.0.36` (n32) | 76 → 0 | 14 → 0 | +64 bytes |

### Results on the R10000

The same programs, built with the toolchain before and after the patch:

| Test | before | after |
| --- | ---: | ---: |
| `multdiv.n32`, lost counts | about 2000 in 3 s | 0 |
| the two known triangles, drawn again and again | 45 to 57 wrong of 250 | 0 of 800 |
| 2000 random triangles, MIPS III | 2 wrong | 0 in 6 runs |
| 2000 random triangles, MIPS IV | 3 wrong | 0 in 6 runs |

**The patch costs no measurable time.** The times after the patch, divided by those
before it (geometric mean; above 1 is slower):

| Programs | Times compared | after / before |
| --- | ---: | ---: |
| pseudo-SIMD `bench`, GCC, MIPS III | 94 | 1.000 |
| pseudo-SIMD `bench`, GCC, MIPS IV | 94 | 1.001 |
| SDL and SDL_mixer: pixels, triangles, sound, MP3 | 84 | 0.999 |
| the same `bench` from MIPSpro, not built again | 188 | 1.000 |

Single loops moved by up to 9 % in both directions with GCC, and by up to 3 % in the
MIPSpro programs, which did not change at all. Doom and the SGUG packages were not
measured again.

### On the R5000

The R5000 does not have the error, but it runs the same code. All tests gave the
right results there as well. The times are those of patches 36 and 37 together
(37 adds a branch-likely to the loops of atomic operations):

| Programs | Times compared | after / before |
| --- | ---: | ---: |
| pseudo-SIMD `bench`, GCC, MIPS III | 94 | 1.001 |
| pseudo-SIMD `bench`, GCC, MIPS IV | 94 | 1.001 |
| SDL and SDL_mixer: pixels, triangles, sound, MP3 | 84 | 1.001 |

Two fills of triangles were 12 and 14 % slower. We measured them again, each program
beside a copy of itself: 5 and 6 % on average, while a program and its own copy
differed by up to 27 %. So no slowdown is shown, but one of a few per cent in
these two fills cannot be excluded.

### Tests

`make check` counts both patterns in `libgcc`, `libstdc++` and
`tests/compat/multdiv.c`, for n32, o32 and n64 and for nine sets of flags. The guest
also runs `multdiv.n32`. It repeats a loop for two seconds and counts how often a
block was executed. Built with the toolchain before the patch, it lost about 2000
counts in three seconds on the R10000 (1989, 1953 and 1977 in three runs). On other
processors it always passes.

### Other ways, and why not

| Way | Against it |
| --- | --- |
| `-fno-delayed-branch` as the default | Leaves every delay slot empty, in all code. The cost was not measured. |
| Change the loop in SDL | Helps only this loop. |
| Correct the kernel | Every user would have to patch the kernel of the machine. |

### What stays open

- **Code that GCC does not compile:** assembler files with their own delay
  slots, and programs built with other GCC versions, such as those of SGUG-RSE.
- **`-mdivide-breaks`** writes a `div` into a delay slot itself. It is not the
  default.
- **Programs built before the patch** have to be compiled again, with their
  static libraries. `libgcc_s.so.1` and `libstdc++.so.6` have to be replaced too.
- **Other IRIX versions** and other revisions of the R10000 were not examined.

The programs of the proof are in `tmp/sdl3/r10bug/` (not in git): `war.c`,
`war.s`, and `count.py`, which counts the delay slots of any program.
