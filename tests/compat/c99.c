/* The C99 library through the IRIX headers, built with -std=c99: __c99 is
   predefined (patch 18), the classification macros use GCC builtins and
   <complex.h>, <fenv.h> work with GCC (patches/sysroot/02).  The same source
   runs on the host to give the expected output.  */
#include <complex.h>
#include <fenv.h>
#include <float.h>
#include <inttypes.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>

int
main (void)
{
  volatile double half = 2.5, zero = 0.0, tiny = DBL_MIN / 4;
  double complex z = 3.0 + 4.0 * I;
  long long ll = llround (half * 3);
  char buf[32];
  int fe;

  feclearexcept (FE_ALL_EXCEPT);
  half = half / zero;
  fe = fetestexcept (FE_DIVBYZERO) != 0;
  snprintf (buf, sizeof buf, "%" PRId64, (int64_t) -1234567890123LL);
  printf ("c99: round=%g trunc=%g ll=%lld cbrt=%g hypot=%g isinf=%d "
          "sub=%d nan=%d cabs=%g creal=%g fe=%d strtof=%g %s\n",
          round (2.5), trunc (-2.7), ll, cbrt (27.0), hypot (3.0, 4.0),
          isinf (half) != 0, fpclassify (tiny) == FP_SUBNORMAL,
          isnan (nan ("")) != 0, cabs (z), creal (z * I), fe,
          strtof ("1.5", NULL), buf);
  return 0;
}
