/* Patch 23: GCC 15 and 16 died with an internal compiler error in
   mips_load_store_insns on the low byte of a stack address (lua 5.3's
   makeseed hashes &h) at -O1 and above.  */
#include <stdio.h>

__attribute__ ((noinline)) unsigned int
low_byte (void)
{
  unsigned int h = 0;
  unsigned long p = (unsigned long) &h;
  return (unsigned int) p & 0xff;
}

int
main (void)
{
  unsigned int b = low_byte ();
  /* n32 stack slots are 4-byte aligned at least.  */
  printf ("stack byte: %s\n", b < 256 && (b & 3) == 0 ? "ok" : "bad");
  return 0;
}
