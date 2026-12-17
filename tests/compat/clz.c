/* Patch 24: MIPS III/IV have no clz, so these builtins call libgcc
   (__clzdi2, __ctzdi2, __ffsdi2, ...).  Check them against a plain loop for
   every bit position and some mixed values.  */
#include <stdio.h>

static int
ref_clz64 (unsigned long long x)
{
  int n = 0;
  while (!(x & (1ULL << 63)))
    {
      x <<= 1;
      n++;
    }
  return n;
}

static int
ref_ctz64 (unsigned long long x)
{
  int n = 0;
  while (!(x & 1))
    {
      x >>= 1;
      n++;
    }
  return n;
}

int
main (void)
{
  /* volatile: keep the arguments unknown so the calls are not folded.  */
  static volatile unsigned long long v;
  unsigned long long x;
  int i, j, errors = 0;

  for (i = 0; i < 64; i++)
    for (j = 0; j <= i; j += 7)
      {
	v = (1ULL << i) | (1ULL << j) | ((1ULL << j) >> 1);
	x = v;
	if (__builtin_clzll (x) != ref_clz64 (x)
	    || __builtin_ctzll (x) != ref_ctz64 (x)
	    || __builtin_ffsll (x) != ref_ctz64 (x) + 1
	    || (x >> 32 == 0
		&& (__builtin_clz ((unsigned) x) != ref_clz64 (x) - 32
		    || __builtin_ctz ((unsigned) x) != ref_ctz64 (x))))
	  {
	    if (errors++ < 5)
	      printf ("bad: %016llx clzll %d ctzll %d\n", x,
		      __builtin_clzll (x), __builtin_ctzll (x));
	  }
      }
  v = 0;
  if (__builtin_ffsll (v) != 0)
    errors++;
  printf ("clz: %s\n", errors ? "FAIL" : "ok");
  return errors != 0;
}
