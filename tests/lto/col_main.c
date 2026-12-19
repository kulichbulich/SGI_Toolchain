/* LTO partition test (patch 33), main half: sets the pointers that
   col_draw() in col_draw.c reads, draws 320 columns and prints a checksum
   of the frame.  */
#include <stdio.h>

const unsigned char *col_source;
const unsigned char *col_map;

void col_draw (unsigned char *dest, int count, unsigned frac, unsigned step);

static unsigned char tex[2][128];
static unsigned char map[2][256];
static unsigned char frame[320 * 200];

__attribute__ ((noinline)) static void
col_setup (unsigned x)
{
  col_source = tex[x & 1];
  col_map = map[(x >> 1) & 1];
}

int
main (void)
{
  unsigned i, sum = 0;

  for (i = 0; i < 128; i++)
    {
      tex[0][i] = i * 7;
      tex[1][i] = i * 13 + 5;
    }
  for (i = 0; i < 256; i++)
    {
      map[0][i] = 255 - i;
      map[1][i] = i ^ 0x5a;
    }
  for (i = 0; i < 320; i++)
    {
      col_setup (i);
      col_draw (frame + i, 200, i << 12, 0x9000 + i * 37);
    }
  for (i = 0; i < sizeof frame; i++)
    sum = sum * 31 + frame[i];
  printf ("ltopart: %u\n", sum);
  return 0;
}
