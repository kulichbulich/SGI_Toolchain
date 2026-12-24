/* A GOT of more than 64 KB: one quarter of the program (or library).

   $gp-relative loads reach 64 KB, 16380 n32 entries.  Past that, GNU ld
   splits the GOT ("multi-GOT"): every input object uses one of several GOTs.
   IRIX rld knows only the first (primary) one; the ABI's DT_MIPS_* tags
   describe nothing else.  ld therefore fills the others through ordinary
   R_MIPS_REL32 relocations, and it is rld that must apply them.

   Compile with -DPART=0 ... -DPART=3 and link with got.c.  Each part defines
   6144 variables and reads them and those of the next part, so it needs
   12288 entries of its own: no two parts fit into one GOT, and each variable
   sits in two of them.  Every variable has a value of its own, so a wrong
   entry cannot go unnoticed.  */
#include <string.h>

#define CAT_(a, b, c, d) a##b##_##c##d
#define CAT(a, b, c, d) CAT_ (a, b, c, d)
#define V(p, hi, lo) CAT (v, p, hi, lo)

#if PART == 0
# define NEXT 1
#elif PART == 1
# define NEXT 2
#elif PART == 2
# define NEXT 3
#else
# define NEXT 0
#endif

#define HEX(M, p, h) \
  M (p, h, 0) M (p, h, 1) M (p, h, 2) M (p, h, 3) \
  M (p, h, 4) M (p, h, 5) M (p, h, 6) M (p, h, 7) \
  M (p, h, 8) M (p, h, 9) M (p, h, a) M (p, h, b) \
  M (p, h, c) M (p, h, d) M (p, h, e) M (p, h, f)
#define HEX2(M, p, h) \
  HEX (M, p, h##0) HEX (M, p, h##1) HEX (M, p, h##2) HEX (M, p, h##3) \
  HEX (M, p, h##4) HEX (M, p, h##5) HEX (M, p, h##6) HEX (M, p, h##7) \
  HEX (M, p, h##8) HEX (M, p, h##9) HEX (M, p, h##a) HEX (M, p, h##b) \
  HEX (M, p, h##c) HEX (M, p, h##d) HEX (M, p, h##e) HEX (M, p, h##f)
#define KB1(M, p, a, b, c, d) HEX2 (M, p, a) HEX2 (M, p, b) HEX2 (M, p, c) HEX2 (M, p, d)
#define ALL(M, p) \
  KB1 (M, p, 0, 1, 2, 3) KB1 (M, p, 4, 5, 6, 7) KB1 (M, p, 8, 9, a, b) \
  KB1 (M, p, c, d, e, f) KB1 (M, p, 10, 11, 12, 13) KB1 (M, p, 14, 15, 16, 17)

#define ID_(p, h, l) (0x##p##0000 + 0x##h##l)
#define ID(p, h, l) ID_ (p, h, l)

#define DEFINE(p, h, l) int V (p, h, l) = ID (p, h, l);
#define DECLARE(p, h, l) extern int V (p, h, l);
#define CHECK(p, h, l) good += V (p, h, l) == ID (p, h, l);

ALL (DEFINE, PART)
ALL (DECLARE, NEXT)

/* Defined in part 0 and, when the parts are a shared library, in the
   program too: every GOT must then hold the address of the program's.  */
extern int got_preempted;
#if PART == 0
int got_preempted = 1;
#endif

/* Local data: page entries, which rld relocates by itself only in the
   primary GOT.  Large enough to need several pages.  */
static int local[4][16384] = { { 100 + PART }, { 200 + PART }, { 300 + PART },
                               { 400 + PART } };

#define FN_(name, p) name##p
#define FN(name, p) FN_ (name, p)

/* A function called and compared by address from the next part.  */
int FN (got_call, PART) (const char *s) { return strlen (s) + PART; }
extern int FN (got_call, NEXT) (const char *);

struct got_result
{
  int good, preempted, local, called;
  int (*own) (const char *), (*next) (const char *);
  size_t (*libc) (const char *);
};

void
FN (got_part, PART) (struct got_result *r)
{
  int good = 0;

  ALL (CHECK, PART)
  ALL (CHECK, NEXT)
  r->good = good;
  r->preempted = got_preempted;
  r->local = local[0][0] + local[1][0] + local[2][0] + local[3][0];
  r->called = FN (got_call, NEXT) ("four");
  r->own = FN (got_call, PART);
  r->next = FN (got_call, NEXT);
  r->libc = strlen;
}
