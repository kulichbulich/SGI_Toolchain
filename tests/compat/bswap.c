/* bswap.c -- __builtin_bswap16/32/64 against a byte-by-byte reference.

   MIPS before release 2 has no byte-swap instruction.  With patch 32 GCC
   expands the swaps inline with shifts and masks instead of calling
   libgcc's __bswapsi2/__bswapdi2.  The values come from volatile memory,
   so nothing is folded at compile time, and the 32-bit results are also
   compared as sign-extended 64-bit values (an SImode value in a 64-bit
   register must be sign-extended).  Prints "bswap: ok" or the failures.  */
#include <stdio.h>
#include <string.h>

static volatile unsigned long long vals[] = {
  0ULL, 1ULL, 0x80ULL, 0xffULL, 0x0102030405060708ULL, 0x8000000000000000ULL,
  0x0000000080000000ULL, 0x00000000ff000000ULL, 0x00000000000000ffULL,
  0xffffffffffffffffULL, 0x00ff00ff00ff00ffULL, 0xff00ff00ff00ff00ULL,
  0x123456789abcdef0ULL, 0xfedcba9876543210ULL, 0x00000000deadbeefULL,
  0xcafef00d00000000ULL, 0x7fffffffffffffffULL, 0x0000ffff0000ffffULL
};

/* Byte-by-byte, through memory, so that GCC's bswap recognition cannot
   turn the reference into the operation under test.  */
static unsigned long long
ref (unsigned long long x, int n)
{
  unsigned char b[8], r[8];
  unsigned long long y = 0;
  int i;
  for (i = 0; i < n; i++)
    b[i] = (unsigned char) (x >> (8 * i));
  for (i = 0; i < n; i++)
    r[i] = b[n - 1 - i];
  for (i = n - 1; i >= 0; i--)
    {
      volatile unsigned char c = r[i];
      y = (y << 8) | c;
    }
  return y;
}

__attribute__ ((noinline)) static unsigned short s16 (unsigned short x) { return __builtin_bswap16 (x); }
__attribute__ ((noinline)) static unsigned int s32 (unsigned int x) { return __builtin_bswap32 (x); }
__attribute__ ((noinline)) static unsigned long long s64 (unsigned long long x) { return __builtin_bswap64 (x); }
__attribute__ ((noinline)) static long long s32ext (unsigned int x) { return (int) __builtin_bswap32 (x); }

int
main (void)
{
  unsigned i, n = sizeof vals / sizeof vals[0], bad = 0;
  unsigned long long sum = 0;
  for (i = 0; i < n; i++)
    {
      unsigned long long v = vals[i];
      if (s16 ((unsigned short) v) != ref (v & 0xffff, 2))
        { printf ("bswap16 %#llx\n", v); bad++; }
      if (s32 ((unsigned int) v) != ref (v & 0xffffffffULL, 4))
        { printf ("bswap32 %#llx\n", v); bad++; }
      if (s32ext ((unsigned int) v) != (long long) (int) ref (v & 0xffffffffULL, 4))
        { printf ("bswap32 sign %#llx\n", v); bad++; }
      if (s64 (v) != ref (v, 8))
        { printf ("bswap64 %#llx\n", v); bad++; }
      /* The same inline, in a loop.  */
      sum += __builtin_bswap64 (v) ^ __builtin_bswap32 ((unsigned int) (v >> 16));
    }
  if (sum != 0x77d5c67250ec8ac3ULL)
    { printf ("bswap loop sum %#llx\n", sum); bad++; }
  if (bad)
    printf ("bswap: FAIL %u\n", bad);
  else
    printf ("bswap: ok\n");
  return bad != 0;
}
