// eh_regs.cpp -- callee-saved registers after a caught exception.
//
// main keeps nine integers and six doubles live across a call that throws
// through middle(), which itself keeps other values in the same callee-saved
// registers ($16-$23, $30, $f20-$f30 in n32).  When the exception reaches
// main's handler, the unwinder must have put main's values back from
// middle's save slots.  The values come from volatile loads, so the compiler
// cannot recompute them after the call.
#include <cstdio>

static volatile long ivals[9] = { 101, 202, 303, 404, 505, 606, 707, 808, 909 };
static volatile double fvals[6] = { 1.25, 2.5, 3.75, 5.0, 6.25, 7.5 };
static volatile long mvals[9] = { 3, 5, 7, 11, 13, 17, 19, 23, 29 };
static volatile int sink;

__attribute__ ((noinline)) static void thrower (int n)
{
  if (n >= 0)
    throw n;
  sink = n;
}

__attribute__ ((noinline)) static long middle (long k, double y)
{
  long a = mvals[0], b = mvals[1], c = mvals[2], d = mvals[3], e = mvals[4],
       f = mvals[5], g = mvals[6], h = mvals[7], i = mvals[8];
  double p = y * 1.5, q = y * 2.5, r = y * 3.5, s = y * 4.5, t = y * 5.5,
         u = y * 6.5;
  thrower ((int) k);
  return k * (a + b + c + d + e + f + g + h + i) + (long) (p + q + r + s + t + u);
}

int main (int argc, char **)
{
  long a = ivals[0], b = ivals[1], c = ivals[2], d = ivals[3], e = ivals[4],
       f = ivals[5], g = ivals[6], h = ivals[7], i = ivals[8];
  double p = fvals[0], q = fvals[1], r = fvals[2], s = fvals[3],
         t = fvals[4], u = fvals[5];
  int caught = 0;
  try
    {
      sink = (int) middle (argc, argc + 0.5);
    }
  catch (int n)
    {
      caught = n;
    }
  long got[9] = { a, b, c, d, e, f, g, h, i };
  double fgot[6] = { p, q, r, s, t, u };
  unsigned bad = 0;
  for (int j = 0; j < 9; j++)
    if (got[j] != ivals[j])
      bad |= 1u << j;
  for (int j = 0; j < 6; j++)
    if (fgot[j] != fvals[j])
      bad |= 1u << (9 + j);
  if (caught != argc)
    bad |= 1u << 15;
  if (bad)
    std::printf ("eh regs: FAIL %#x\n", bad);
  else
    std::printf ("eh regs: ok\n");
  return bad != 0;
}
