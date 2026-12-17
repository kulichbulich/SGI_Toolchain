/* long double must be IRIX's pair of doubles (106-bit mantissa), the format
   of IRIX libc (printf, strtold), libm (sqrtl) and MIPSpro code.  GCC's
   arithmetic goes through libc's __q_* routines (patch 15).  Prints
   "long double: ok" or the failed checks.  */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>

extern long double sqrtl (long double);

static int fails;

static void
check (const char *what, int ok)
{
  if (!ok)
    {
      printf ("long double: FAIL %s\n", what);
      fails++;
    }
}

int
main (void)
{
  volatile long double one = 1.0L, three = 3.0L, two = 2.0L;
  volatile long long big = 1000000000000000001LL;
  long double third = one / three, r, d;
  char buf[64];

  check ("sizeof 16", sizeof (long double) == 16);
  check ("__LDBL_MANT_DIG__ 106", __LDBL_MANT_DIG__ == 106);
  /* 1 + 2^-80 needs the low double.  */
  check ("1 + 2^-80 != 1", one + 0x1p-80L != one);
  /* libc prints the value GCC computed: more digits than a double has.  */
  snprintf (buf, sizeof buf, "%.25Lf", third);
  check ("printf %.25Lf of 1/3", strcmp (buf, "0.3333333333333333333333333") == 0);
  /* libc parses into the same format.  */
  d = strtold ("0.1", NULL) - 0.1L;
  check ("strtold (0.1) == 0.1L", d < 1e-30L && d > -1e-30L);
  r = sqrtl (two);
  d = r * r - two;
  check ("sqrtl (2)^2 == 2", d < 1e-30L && d > -1e-30L);
  /* Conversions use the low double too.  */
  check ("(long double) 10^18+1", (long long) (long double) big == big);
  check ("(unsigned) 4e9L", (unsigned) (one * 4e9L) == 4000000000u);
  check ("compare", third < 0.3333333333333333334L && third > 0.3333333333333333333L);
  if (!fails)
    printf ("long double: ok\n");
  return fails != 0;
}
