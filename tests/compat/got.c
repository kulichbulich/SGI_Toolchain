/* Main program of the 64 KB GOT test, see gotpart.c.  -DPREEMPT when the
   parts are in a shared library: the program's got_preempted wins there.  */
#include <stdio.h>
#include <string.h>

struct got_result
{
  int good, preempted, local, called;
  int (*own) (const char *), (*next) (const char *);
  size_t (*libc) (const char *);
};

extern void got_part0 (struct got_result *), got_part1 (struct got_result *);
extern void got_part2 (struct got_result *), got_part3 (struct got_result *);

#ifdef PREEMPT
int got_preempted = 2;
# define EXPECTED 2
#else
# define EXPECTED 1
#endif

int
main (void)
{
  static void (*const part[4]) (struct got_result *)
    = { got_part0, got_part1, got_part2, got_part3 };
  struct got_result r[4];
  int i, fail = 0;

#define EXPECT(what, got, want) \
  if ((got) != (want)) \
    printf ("got: part %d: %s %ld, expected %ld\n", i, what, \
            (long) (got), (long) (want)), fail = 1

  for (i = 0; i < 4; ++i)
    part[i] (&r[i]);
  for (i = 0; i < 4; ++i)
    {
      EXPECT ("variables", r[i].good, 2 * 6144);
      EXPECT ("got_preempted", r[i].preempted, EXPECTED);
      EXPECT ("local data", r[i].local, 1000 + 4 * i);
      EXPECT ("call", r[i].called, 4 + (i + 1) % 4);
      EXPECT ("function address", r[i].next, r[(i + 1) % 4].own);
      EXPECT ("strlen address", r[i].libc, strlen);
    }
  if (!fail)
    printf ("got: ok\n");
  return fail;
}
