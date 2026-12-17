/*
 * SGI_Toolchain: copied unchanged (below this note) from
 * SGI_Benchmark/bugs/lwxc1/; "gcc92_bug.md" and "check.sh" in the text mean
 * the files of that project. With GCC 15 build it with -std=gnu17 (the gnu23
 * default rejects IRIX's signal() prototype). TEST 1 uses inline asm, so it
 * shows the CPU behaviour whatever the compiler does; patch 14 changes what
 * TEST 2's gather() compiles to (no lwxc1 by default). MIPS IV only: run it
 * on an R5000/R10000, never on an R4400 or its emulator.
 *
 * lwxc1_bug.c — a self-checking demonstration of the GCC MIPS-backend defect
 * diagnosed in ../../gcc92_bug.md.
 *
 * KNOWN UPSTREAM as GCC PR target/78176, filed 2016-11-01 and still open; see
 * gcc92_bug.md §5b.  Two things in that thread bear directly on the shape of
 * this file, and both were already answered here before it was read:
 *
 *   - comment #2 and #11 dismiss the original report as undefined behaviour
 *     (a pointer that wraps).  TEST 1 builds the register pair in inline asm,
 *     so there is no C-level pointer to call undefined; TEST 2 is a plain
 *     in-bounds gather with no UB anywhere.
 *   - comment #5 says the mitigation belongs in the kernel, via status.UX, and
 *     notes the bit needed for n32 "is only missing in MIPSIV cores".  The
 *     machine this program is for is an R5000: a MIPS IV core, running n32.
 *
 * THE CLAIM BEING DEMONSTRATED, in one sentence:
 *
 *     GCC's MIPS backend describes the indexed floating-point loads as
 *     (plus:SI reg reg) — modular, wrapping, 32-bit addition — and implements
 *     them with an instruction whose address adder is 64 bits wide and does
 *     NOT wrap.  Those are different operations, and an address pair built for
 *     the first can be rejected by the second.
 *
 * Build for IRIX 6.5 / N32 / MIPS IV:
 *
 *     mips-sgi-irix6n32-gcc -mabi=n32 -march=mips4 -O2 -o lwxc1_bug lwxc1_bug.c
 *
 * Run on a MIPS IV machine (R5000/R8000/R10000 — an R4400 is MIPS III and has
 * no lwxc1 at all):
 *
 *     ./lwxc1_bug            # both tests
 *     ./lwxc1_bug -q         # exit status only, no output
 *
 * Exit status: 0 = the defect was NOT observed, 1 = it WAS.  So a passing exit
 * status means the machine or compiler is not affected, which is the useful
 * polarity for a regression test.
 *
 * ---------------------------------------------------------------------------
 * WHY THIS IS DETERMINISTIC WHERE THE ORIGINAL CRASH WAS NOT
 *
 * lame crashed because GCC's induction-variable biasing happened to split one
 * address into a base and an index that both landed just above 0x80000000.
 * Whether that happens depends on register allocation, so reproducing it by
 * writing C and hoping is a bad experiment: gcc92-n32/O2-isa-mips4 emits 99 of
 * these loads and does NOT crash, purely by luck.
 *
 * So TEST 1 does not ask the compiler to choose the split.  It chooses the
 * split itself and hands both halves to the two instructions in turn.  That
 * isolates exactly the claim above and nothing else: same operands, same
 * intended address, two instructions, and only one of them works.
 *
 * TEST 2 then asks the separate question — does the compiler actually GENERATE
 * that shape from ordinary C? — and answers it in the disassembly rather than
 * at runtime.
 *
 * C89 throughout: this has to build with MIPSpro and with GCC 9.2 as well as
 * with GCC 15.  No // comments, no declarations after statements, no long long.
 * ---------------------------------------------------------------------------
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <signal.h>
#include <setjmp.h>

/* The value stored in the target float.  Chosen so that a partial or
 * byte-swapped load cannot accidentally look correct: 0x4048f5c3 has a
 * different value in all four rotations. */
#define MAGIC 3.14f

static int quiet = 0;

static void
say(const char *s)
{
    if (!quiet) {
        fputs(s, stdout);
        fflush(stdout);          /* flushed, because the next line may SIGBUS */
    }
}

/* --- catching the fault ----------------------------------------------------
 * sigsetjmp/siglongjmp rather than letting it die, so the program can report
 * BOTH results and be used as a test.  A bare crash would prove the same thing
 * but could not distinguish "the unsafe load faulted" (the finding) from "the
 * program was broken before it got there".
 *
 * volatile sig_atomic_t: the handler writes it and main reads it. */
static sigjmp_buf jump;
static volatile sig_atomic_t caught_signo = 0;

static void
on_fault(int signo)
{
    caught_signo = signo;
    siglongjmp(jump, 1);
}

/* ===========================================================================
 * TEST 1 — the two instructions, the same operands, by hand.
 *
 * Set up, for a real float at address A:
 *
 *     index = 0x90000000                 bit 31 set
 *     base  = A - index   (mod 2^32)     bit 31 set for any A < 0x90000000
 *
 * Then:
 *     32-bit modular sum  base + index  ==  A          <- the address meant
 *     64-bit sum of the sign-extended halves:
 *         0xffffffff_8xxxxxxx + 0xffffffff_90000000
 *       = 0xffffffff_0xxxxxxx                          <- bits 63..32 all ones
 *                                                         while bit 31 is 0
 *
 * The second is not a sign-extended 32-bit value.  In 32-bit addressing mode
 * MIPS requires bits 63..31 to be identical, so the CPU raises AdEL (address
 * error on load) and reports BadVAddr truncated to the low 32 bits — which is
 * why the faulting address in a core dump looks perfectly valid and tells you
 * nothing.  This is the arithmetic in gcc92_bug.md §4, with the same shape:
 * there, base = 0x800c28e8 and index = 0x90013424.
 *
 * Both loads are written in inline asm.  Not to be clever — to remove the
 * compiler from the experiment entirely.  If this were written in C, GCC would
 * choose the instruction and the split, and a passing result would prove only
 * that it chose differently today.
 * ===========================================================================
 */
static int
test_pair(void)
{
    /* `static`, not automatic: a stack address would put the target within a
     * few KB of 0x80000000 on IRIX N32 (the stack sits just below it), and
     * then `base` could be small and positive and the arithmetic would not
     * wrap.  A static lands in .data around 0x10000000, which is the case the
     * bug report is about. */
    static float target;
    static float sink;

    unsigned int addr, base, index;
    unsigned int lo32;
    float got_safe, got_unsafe;
    int failed = 0;
    char buf[256];

    target = MAGIC;
    sink = 0.0f;

    /* (unsigned long) first: on N32 a pointer is 32 bits, but going straight
     * to unsigned int would be a narrowing cast on any ABI where it is not. */
    addr  = (unsigned int) (unsigned long) &target;
    index = 0x90000000u;
    base  = addr - index;        /* unsigned: wraps by definition, not UB */

    sprintf(buf,
        "  &target = 0x%08lx\n"
        "  index   = 0x%08lx   (sign-extends to 0xffffffff%08lx)\n"
        "  base    = 0x%08lx   (sign-extends to 0xffffffff%08lx)\n",
        (unsigned long) addr,
        (unsigned long) index, (unsigned long) index,
        (unsigned long) base,  (unsigned long) base);
    say(buf);

    lo32 = base + index;         /* 32-bit modular — what addu/subu compute */
    sprintf(buf,
        "  32-bit sum  base+index = 0x%08lx  %s\n"
        "  64-bit sum             = 0xffffffff%08lx  <- bits 63..32 ones,"
        " bit 31 zero: NOT sign-extended\n\n",
        (unsigned long) lo32,
        (lo32 == addr) ? "== &target, the address meant" : "*** setup wrong ***",
        (unsigned long) lo32);
    say(buf);

    if (lo32 != addr) {
        say("  SETUP FAILED — not a valid experiment, not reporting a verdict.\n");
        return 2;
    }

#if !defined(__mips) || !defined(_MIPS_SIM)
    say("  not a MIPS target — nothing to test.\n");
    return 2;
#else

    /* --- 1a: addu, then an ordinary lwc1.  This is what the compiler does
     * when it does NOT use the indexed form, and it is correct: addu discards
     * the carry out of bit 31 and re-sign-extends, so the address register
     * holds exactly sign_extend(0x10xxxxxx). */
    say("  1a. addu + lwc1   (32-bit wrapping add, then a plain load)\n");
    got_safe = 0.0f;
    if (sigsetjmp(jump, 1) == 0) {
        signal(SIGBUS, on_fault);
        signal(SIGSEGV, on_fault);
        __asm__ __volatile__ (
            "addu   $3,%1,%2\n\t"
            "lwc1   $f0,0($3)\n\t"
            "swc1   $f0,%0\n\t"
            : "=m" (got_safe)
            : "d" (base), "d" (index)
            : "$3", "$f0");
        signal(SIGBUS, SIG_DFL);
        signal(SIGSEGV, SIG_DFL);
        sprintf(buf, "      loaded %.2f  %s\n", (double) got_safe,
                (got_safe == MAGIC) ? "OK" : "*** WRONG VALUE ***");
        say(buf);
        if (got_safe != MAGIC)
            failed = 1;
    } else {
        signal(SIGBUS, SIG_DFL);
        signal(SIGSEGV, SIG_DFL);
        sprintf(buf, "      *** FAULTED (signal %d) — unexpected;"
                     " the safe form should always work ***\n",
                (int) caught_signo);
        say(buf);
        failed = 1;
    }

    /* --- 1b: lwxc1, the indexed form, with THE SAME TWO REGISTERS.
     *
     * mips.md prints this as  <insn> %0,%1(%2)  for (mem (plus op1 op2)), so
     * the assembler syntax is  lwxc1 $fd, rIndex(rBase)  and the two are
     * simply summed.  Same operands as 1a, same intended address. */
    say("  1b. lwxc1         (the SAME two registers, one instruction)\n");
    caught_signo = 0;
    got_unsafe = 0.0f;
    if (sigsetjmp(jump, 1) == 0) {
        signal(SIGBUS, on_fault);
        signal(SIGSEGV, on_fault);
        __asm__ __volatile__ (
            ".set push\n\t"
            ".set arch=mips4\n\t"
            "lwxc1  $f0,%1(%2)\n\t"
            "swc1   $f0,%0\n\t"
            ".set pop\n\t"
            : "=m" (got_unsafe)
            : "d" (index), "d" (base)
            : "$f0");
        signal(SIGBUS, SIG_DFL);
        signal(SIGSEGV, SIG_DFL);
        sprintf(buf, "      loaded %.2f  %s\n", (double) got_unsafe,
                (got_unsafe == MAGIC) ? "no fault on this CPU"
                                      : "*** WRONG VALUE, no fault ***");
        say(buf);
        if (got_unsafe != MAGIC)
            failed = 1;
        else
            say("\n  VERDICT: this CPU tolerated the 64-bit sum. The RTL/insn\n"
                "  mismatch is still real, but this machine does not enforce\n"
                "  the sign-extension requirement on this path.\n");
    } else {
        signal(SIGBUS, SIG_DFL);
        signal(SIGSEGV, SIG_DFL);
        sprintf(buf,
            "      *** FAULTED, signal %d (%s) ***\n\n", (int) caught_signo,
            caught_signo == SIGBUS ? "SIGBUS" :
            caught_signo == SIGSEGV ? "SIGSEGV" : "?");
        say(buf);
        say("  VERDICT: THE DEFECT IS REAL AND OBSERVED ON THIS MACHINE.\n"
            "  The same two registers, holding the same two sign-extended\n"
            "  32-bit values, produce a working load through addu+lwc1 and a\n"
            "  fault through lwxc1. gcc/config/mips/mips.md describes lwxc1 as\n"
            "  (plus:SI reg reg) and that description is false.\n");
        failed = 1;
    }
    sink = got_safe + got_unsafe;   /* keep both live */
    return failed;
#endif
}

/* ===========================================================================
 * TEST 2 — does the COMPILER generate that shape from ORDINARY, VALID C?
 *
 * A different question from test 1, and it is answered in the disassembly
 * rather than at runtime.  `check.sh` beside this file makes the assertion.
 *
 * THIS FUNCTION CONTAINS NO UNDEFINED BEHAVIOUR AND IS NOT EXPECTED TO CRASH,
 * and both of those are deliberate.
 *
 * The obvious way to force a crash from C would be to build a pointer that is
 * already biased below the array — `p = a - 0x24000000` — and index it back.
 * That would reproduce the fault reliably and prove nothing, because forming
 * such a pointer is out-of-bounds arithmetic and therefore undefined: the
 * answer would be "your test program is broken", and it would be right.  So
 * this test does not do it.
 *
 * Instead: a plain gather, `a[idx[i]]`, with every index in bounds.  Entirely
 * defined C.  MEASURED — GCC 9.2.0 and GCC 15.2.0 compile this loop to
 * BYTE-IDENTICAL code at -O2 -march=mips4:
 *
 *     sll   v0,v0,0x2          <- index scaled to bytes
 *     lwxc1 $f1,a0(v0)         <- base + scaled index, in one 64-bit adder
 *
 * That is the whole exposure.  The base is a real pointer and the index is
 * whatever the data says; nothing in the generated code constrains their sum
 * to be representable, and nothing in the RTL that produced it knows the sum
 * is computed in 64 bits.  Whether a given run overflows depends on where the
 * object lands and on the values in idx[] — which is exactly why lame crashed
 * in one cell and not in another, and why gcc92-n32/O2-isa-mips4 emits 99 of
 * these and survives.
 *
 * A gather is not an exotic shape: it is a table lookup.  lame's
 * psychoacoustics is full of them, and psymodel.c is where the core landed.
 *
 * `noinline` and a result that depends on every element, so nothing folds away.
 * ===========================================================================
 */
#if defined(__GNUC__)
__attribute__((noinline))
#endif
float
gather(const float *a, const int *idx, int n)
{
    float s = 0.0f;
    int i;
    for (i = 0; i < n; ++i)
        s += a[idx[i]];
    return s;
}

#define NGATHER 1024
static float arr_a[NGATHER];
static int   arr_i[NGATHER];

static int
test_codegen(void)
{
    int i;
    float s, want;
    char buf[160];

    want = 0.0f;
    for (i = 0; i < NGATHER; ++i) {
        arr_a[i] = (float) (i & 7) + 1.0f;
        arr_i[i] = (i * 7) & (NGATHER - 1);   /* in bounds, and not the identity */
    }
    for (i = 0; i < NGATHER; ++i)
        want += arr_a[arr_i[i]];

    s = gather(arr_a, arr_i, NGATHER);
    sprintf(buf, "  gather() = %.1f  (expected %.1f)  %s\n",
            (double) s, (double) want,
            (s == want) ? "OK" : "*** WRONG ***");
    say(buf);
    say("  Valid C, in-bounds, and not expected to fault. What matters is the\n"
        "  INSTRUCTION it compiles to — run check.sh on the host to assert it.\n");
    return (s == want) ? 0 : 1;
}

int
main(int argc, char **argv)
{
    int rc1, rc2;

    if (argc > 1 && strcmp(argv[1], "-q") == 0)
        quiet = 1;

    say("lwxc1_bug — GCC MIPS backend: (plus:SI a b) implemented with a\n"
        "            64-bit non-wrapping address adder.  See gcc92_bug.md.\n\n");

    say("TEST 1 — the same operand pair through both instructions\n");
    rc1 = test_pair();

    say("\nTEST 2 — does plain C produce the indexed form at all?\n");
    rc2 = test_codegen();

    if (rc1 == 2) {
        say("\nRESULT: not applicable on this target.\n");
        return 2;
    }
    if (rc1 != 0 || rc2 != 0) {
        say("\nRESULT: DEFECT OBSERVED (exit 1).\n");
        return 1;
    }
    say("\nRESULT: defect not observed on this machine (exit 0).\n");
    return 0;
}
