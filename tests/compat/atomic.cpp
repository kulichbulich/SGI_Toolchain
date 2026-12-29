/* ll/sc loops (patch 37).  On an R10000 before revision 3.0 they need a
   branch-likely instruction after the sc.  check.sh looks at the machine
   code; this program checks that every kind of loop still computes the right
   values: 8 to 64 bits, all operations, compare and exchange, and shared_ptr
   and counters used from two threads.  */
#include <atomic>
#include <cstdio>
#include <memory>
#include <pthread.h>

static int bad;

template <class T> __attribute__ ((noinline)) void
all (T a, T b)
{
  struct { T before; std::atomic<T> v; T after; } s;
  s.before = s.after = (T) 0x5a;
  s.v = a;
  bad += s.v.fetch_add (b) != a || s.v != (T) (a + b);
  bad += s.v.fetch_sub (b) != (T) (a + b) || s.v != a;
  bad += s.v.fetch_and (b) != a || s.v != (T) (a & b);
  s.v = a;
  bad += s.v.fetch_or (b) != a || s.v != (T) (a | b);
  s.v = a;
  bad += s.v.fetch_xor (b) != a || s.v != (T) (a ^ b);
  s.v = a;
  bad += __atomic_fetch_nand ((T *) &s.v, b, __ATOMIC_SEQ_CST) != a
	 || s.v != (T) ~(a & b);
  s.v = a;
  bad += s.v.exchange (b) != a || s.v != b;
  T want = a;
  bad += s.v.compare_exchange_strong (want, a) || want != b || s.v != b;
  bad += !s.v.compare_exchange_strong (want, a) || s.v != a;
  bad += s.before != (T) 0x5a || s.after != (T) 0x5a;
}

static std::atomic<int> count;
static std::atomic<long long> wide;
static std::atomic<unsigned char> bytes[8];
static std::shared_ptr<int> shared (new int (7));

static void *
work (void *)
{
  for (int i = 0; i < 20000; i++)
    {
      std::shared_ptr<int> p = shared;
      count += *p;
      wide.fetch_add (1LL << 33, std::memory_order_relaxed);
      bytes[i & 7]++;
      if (i % 1000 == 0)
	sched_yield ();
    }
  return 0;
}

int
main ()
{
  all<signed char> (-100, 77);
  all<unsigned char> (200, 100);
  all<short> (-30000, 12345);
  all<unsigned short> (50000, 40000);
  all<int> (-2000000000, 1234567890);
  all<unsigned> (4000000000u, 3000000000u);
  all<long long> (-9000000000000000000LL, 1234567890123456789LL);
  pthread_t t[2];
  for (int i = 0; i < 2; i++)
    pthread_create (&t[i], 0, work, 0);
  for (int i = 0; i < 2; i++)
    pthread_join (t[i], 0);
  bad += count != 2 * 20000 * 7 || wide != 2 * 20000 * (1LL << 33)
	 || shared.use_count () != 1;
  for (int i = 0; i < 8; i++)
    bad += bytes[i] != (unsigned char) (2 * 20000 / 8);
  if (bad)
    printf ("atomic: %d wrong\n", bad);
  else
    printf ("atomic: ok\n");
  return bad != 0;
}
