/* Branch-likely default (patch 28): GCC fills a delay slot with an annulled
   branch-likely when nothing independent fits before a branch it rates as
   taken.  These loops give it such branches.  check.sh counts beql/bnezl/...
   in the object code; on IRIX the program checks that the default build and
   the -mbranch-likely build compute the same values.  */
#include <stdio.h>

#define EXPECT 2240181649u  /* host gcc -O0, -O2, -O3 with ASan/UBSan */

struct seq { unsigned lit, match, off; };

__attribute__ ((noinline)) unsigned
copy_seqs (unsigned char *dst, const unsigned char *src,
           const struct seq *s, int n)
{
  unsigned pos = 16, sum = 0;   /* matches reach back up to 8 bytes */
  for (int i = 0; i < n; i++)
    {
      for (unsigned k = 0; k < s[i].lit; k++)
        dst[pos + k] = src[(pos + k) & 1023];
      pos += s[i].lit;
      if (s[i].match > 8)
        for (unsigned k = 0; k < s[i].match; k++)
          dst[pos + k] = dst[pos + k - s[i].off];
      else
        for (unsigned k = 0; k < s[i].match; k++)
          dst[pos + k] ^= (unsigned char) k;
      pos += s[i].match;
      sum = sum * 31 + dst[pos - 1];
    }
  return sum ^ pos;
}

__attribute__ ((noinline)) int
count_matches (const unsigned char *a, const unsigned char *b, int n)
{
  int c = 0;
  for (int i = 0; i < n; i++)
    if (a[i] == b[i])
      c += a[i] > 8 ? 2 : 1;
  return c;
}

int
main (void)
{
  static unsigned char src[1024], dst[70000];
  static struct seq s[2000];
  unsigned x = 12345, r;
  for (int i = 0; i < 1024; i++)
    src[i] = (unsigned char) (x = x * 1103515245 + 12345) >> 3;
  for (int i = 0; i < 2000; i++)
    {
      x = x * 1103515245 + 12345;
      s[i].lit = (x >> 8) & 7;
      s[i].match = (x >> 12) & 15;
      s[i].off = 1 + ((x >> 16) & 7);
    }
  r = copy_seqs (dst, src, s, 2000);
  r = r * 7 + (unsigned) count_matches (dst + 16, dst + 17, 60000);
  printf ("branchlikely: %s %u\n", r == EXPECT ? "ok" : "FAIL", r);
  return r != EXPECT;
}
