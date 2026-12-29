/* Multiplications in delay slots (patch 36).

   On an R10000, IRIX looks at the instruction before the one that an
   interrupt stopped.  If it is a mult or div whose result is in LO, IRIX goes
   back to it, or to the branch before it if it is in that branch's delay
   slot.  But the program may have come there with a jump, after another copy
   of the same multiplication.  Then IRIX runs a branch that the program never
   reached.

   GCC used to make such copies.  In walk() the block "v < 0" ends in a jump to
   the multiplication, and reorg put a copy of it into the delay slot.  The
   block "v >= limit" comes next in memory.  The program jumps to it, and LO
   still has the product of the last round.  So IRIX took the jump at the end
   of the block "v < 0", and the block "v >= limit" was left out.

   check.sh looks at the machine code.  On IRIX the program runs the loop for
   two seconds and counts; built without the patch it loses counts on an
   R10000.  */
#include <stdio.h>
#include <time.h>

__attribute__ ((noinline)) unsigned
walk (const int *k, int n, int pitch, int limit, unsigned *count)
{
  unsigned s = 0;
  for (int i = 0; i < n; i++)
    {
      int v = k[i];
      if (__builtin_expect (v < 0, 0))
        v = -v % limit;
      else if (__builtin_expect (v >= limit, 0))
        ++*count;
      s += (unsigned) (v * pitch);
    }
  return s;
}

int
main (void)
{
  static int k[1000];
  unsigned rounds = 0, count = 0, bad = 0;
  time_t end = time (NULL) + 2;
  for (int i = 0; i < 1000; i++)
    k[i] = 1000;
  while (time (NULL) < end)
    for (int j = 0; j < 100; j++, rounds += 1000)
      bad += walk (k, 1000, 640, 100, &count) != 640000000u;
  if (count != rounds || bad)
    printf ("multdiv: %u counts lost, %u wrong sums\n", rounds - count, bad);
  else
    printf ("multdiv: ok\n");
  return count != rounds || bad;
}
