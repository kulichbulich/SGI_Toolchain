/* vecarg.c -- GCC PR middle-end/128957 (patch 29): a 4-byte GCC vector
   passed by value arrives left-justified in a 64-bit register; the callee
   must extract it with an arithmetic shift, so that the 32-bit value is
   sign-extended as MIPS64 requires.  GCC 6 to 16.2 used a logical shift:
   for { -1, 2 } the int compare and the bit copy below failed at -O1 and
   above.  Prints "vecarg: ok". */
#include <stdio.h>
#include <string.h>

typedef short v2hi __attribute__ ((vector_size (4)));
typedef signed char v4qi __attribute__ ((vector_size (4)));

__attribute__ ((noipa)) static int
eq_v2hi (v2hi v, int k)
{
  int i;
  memcpy (&i, &v, 4);
  return i == k;
}

__attribute__ ((noipa)) static int
lt_v2hi (v2hi v, int k)
{
  return (int) v < k;
}

__attribute__ ((noipa)) static long long
widen_v4qi (v4qi v)
{
  return (int) v;
}

int
main (void)
{
  v2hi a = { -1, 2 };
  v4qi b = { -128, 1, 2, 3 };
  int ka, kb, fail = 0;

  memcpy (&ka, &a, 4);
  memcpy (&kb, &b, 4);
  if (!eq_v2hi (a, ka))
    fail |= 1;
  if (lt_v2hi (a, ka))
    fail |= 2;
  if (!lt_v2hi (a, ka + 1))
    fail |= 4;
  if (widen_v4qi (b) != (long long) kb)
    fail |= 8;
  if (fail)
    printf ("vecarg: FAIL %d\n", fail);
  else
    printf ("vecarg: ok\n");
  return fail;
}
