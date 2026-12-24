/* Backtraces in a debugger: a chain of calls through the kinds of frames
   that confuse unwinders on MIPS.  Every function has a call after which it
   still needs $ra, so each frame's return address is on the stack, and every
   caller passes a value the callee's argument must show.

     main -> plain (1) -> big_frame (2) -> uses_alloca (3) -> by_pointer (4)
          -> saves_all (5) -> bt_stop (6)

   big_frame's frame is larger than 32 KB (the prologue cannot use one addiu),
   uses_alloca addresses its frame through $fp, by_pointer is called through
   a pointer, saves_all saves every callee-saved GPR.  bt_stop is a leaf: its
   return address is only in $31.  */
#include <alloca.h>
#include <stdio.h>
#include <string.h>

#define NOINLINE __attribute__ ((noinline, noclone, noipa))

volatile int bt_sink;
char *volatile bt_buffer;

NOINLINE void
bt_stop (int depth)
{
  bt_sink = depth;
}

NOINLINE int
saves_all (int depth)
{
  int a = bt_sink, b = a + depth, c = b * 3, d = c ^ a, e = d + b, f = e * c;
  int g = f - d, h = g ^ e;

  bt_stop (depth + 1);
  return a + b * 2 + c * 3 + d * 4 + e * 5 + f * 6 + g * 7 + h * 8 + bt_sink;
}

NOINLINE int
by_pointer (int depth)
{
  return saves_all (depth + 1) + 1;
}

int (*volatile bt_pointer) (int) = by_pointer;

NOINLINE int
uses_alloca (int depth)
{
  char *p = alloca (depth * 100);
  int r;

  memset (p, depth, depth * 100);
  r = bt_pointer (depth + 1);
  return r + p[depth];
}

NOINLINE int
big_frame (int depth)
{
  char buffer[100000];
  int r;

  memset (buffer, depth, sizeof buffer);
  bt_buffer = buffer;           /* the array has to exist at -O2 too */
  r = uses_alloca (depth + 1);
  return r + buffer[bt_sink];
}

NOINLINE int
plain (int depth)
{
  return big_frame (depth + 1) + 1;
}

int
main (void)
{
  int r = plain (1);

  printf ("bt: %s\n", r != 0 && bt_sink == 6 ? "ok" : "FAIL");
  return 0;
}
