/* LTO partition test (patch 33), drawing half.  Like Doom's R_DrawColumn:
   the loop stores bytes through one pointer and reads two pointers that
   col_main.c defines and sets.  In one LTO partition they stay local and
   are loaded once; when a balanced link puts this function and their
   writer into different partitions, they become hidden globals and the
   loop reloads both after every byte it stores.  */

extern const unsigned char *col_source;
extern const unsigned char *col_map;

__attribute__ ((noinline)) void
col_draw (unsigned char *dest, int count, unsigned frac, unsigned step)
{
  do
    {
      *dest = col_map[col_source[(frac >> 16) & 127]];
      dest += 320;
      frac += step;
    }
  while (--count);
}
