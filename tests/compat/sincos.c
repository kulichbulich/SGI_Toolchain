/* sin (x) and cos (x) of one x become one call of libm's __dcis (__rcis for
   float) when |x| < 2^50 (2^22), separate calls outside (patch 18): __dcis
   returns 0 for huge arguments.  Compare the merged pair with separate calls
   through pointers, bit for bit.  Prints "sincos: ok" or the mismatches.  */
#include <math.h>
#include <stdio.h>
#include <string.h>

double (*volatile ps) (double) = sin, (*volatile pc) (double) = cos;
float (*volatile psf) (float) = sinf, (*volatile pcf) (float) = cosf;

__attribute__((noinline)) void
pair (double x, double *s, double *c)
{
  *s = sin (x);
  *c = cos (x);
}

__attribute__((noinline)) void
pairf (float x, float *s, float *c)
{
  *s = sinf (x);
  *c = cosf (x);
}

int
main (void)
{
  static const double xs[] = { 0.0, -0.0, 0.5, -3.0, 100.0, 1e15, 0x1p50,
                               -0x1p51, 1e22, 1e300, __builtin_inf () };
  int bad = 0;
  unsigned i;

  for (i = 0; i < sizeof xs / sizeof xs[0]; i++)
    {
      double s, c, s2 = ps (xs[i]), c2 = pc (xs[i]);
      float sf, cf, sf2 = psf ((float) xs[i]), cf2 = pcf ((float) xs[i]);

      pair (xs[i], &s, &c);
      pairf ((float) xs[i], &sf, &cf);
      if (memcmp (&s, &s2, sizeof s) || memcmp (&c, &c2, sizeof c))
        {
          printf ("sincos: FAIL x=%g: %g %g, separate %g %g\n", xs[i], s, c, s2, c2);
          bad++;
        }
      if (memcmp (&sf, &sf2, sizeof sf) || memcmp (&cf, &cf2, sizeof cf))
        {
          printf ("sincos: FAIL float x=%g: %g %g, separate %g %g\n", xs[i],
                  sf, cf, sf2, cf2);
          bad++;
        }
    }
  if (!bad)
    printf ("sincos: ok\n");
  return bad != 0;
}
