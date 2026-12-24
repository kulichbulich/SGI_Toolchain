/* Thread-local storage.  IRIX has none that GCC could use, so __thread goes
   through libgcc's emulation (__emutls_get_address, a pthread key).

   Four threads take turns (mutex + condition variable, nothing spins; see
   pthread.c) and check after every switch that their variables still hold
   what they stored: initialized, zero, over-aligned, 48 in a row (the
   emulation's per-thread table has to grow) and one that a shared library
   defines and also reads itself.  Then many short threads in sequence must
   not leak their 64 KB array each.

   -DTLS_LIB builds the shared library.  */
#include <pthread.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

#ifdef TLS_LIB

__thread int tls_lib_value = 7;
int *tls_lib_address (void) { return &tls_lib_value; }

#else

#ifdef TLS_USE_LIB
extern __thread int tls_lib_value;
extern int *tls_lib_address (void);
#else
__thread int tls_lib_value = 7;
int *tls_lib_address (void) { return &tls_lib_value; }
#endif

#define THREADS 4
#define ROUNDS 200

__thread int initialized = 42;
static __thread int zero;
static __thread double real = 1.5;
static __thread char aligned[24] __attribute__ ((aligned (64))) = "aligned";
static __thread char big[65536];

#define M4(M, n) M (n##0) M (n##1) M (n##2) M (n##3)
#define M16(M, n) M4 (M, n##0) M4 (M, n##1) M4 (M, n##2) M4 (M, n##3)
#define M48(M) M16 (M, 0) M16 (M, 1) M16 (M, 2)
#define DEFINE(n) static __thread int many##n = 0x1##n;
#define FRESH(n) bad += many##n != 0x1##n;
#define SET(n) many##n += id + 1;
#define KEPT(n) bad += many##n != 0x1##n + id + 1;
M48 (DEFINE)

static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t changed = PTHREAD_COND_INITIALIZER;
static int turn, failures;
static void *address[THREADS + 1];

static void
check (int ok, const char *what, int id)
{
  if (!ok && failures++ < 10)
    printf ("tls: thread %d: %s\n", id, what);
}

/* Called with the lock held: let every other thread run once.  */
static void
pass_the_turn (int id)
{
  turn = (turn + 1) % THREADS;
  pthread_cond_broadcast (&changed);
  while (turn != id)
    pthread_cond_wait (&changed, &lock);
}

static void
check_fresh (int id)
{
  int bad = 0;
  size_t i;

  check (initialized == 42, "initialized variable is not fresh", id);
  check (zero == 0, "zero variable is not fresh", id);
  check (real == 1.5, "double is not fresh", id);
  check (strcmp (aligned, "aligned") == 0, "aligned array is not fresh", id);
  check (((size_t) aligned & 63) == 0, "array is not 64-byte aligned", id);
  for (i = 0; i < sizeof big; i += 1021)
    bad += big[i] != 0;
  check (bad == 0, "large array is not zero", id);
  bad = 0;
  M48 (FRESH)
  check (bad == 0, "one of 48 variables is not fresh", id);
  check (tls_lib_value == 7, "library variable is not fresh", id);
  check (tls_lib_address () == &tls_lib_value,
         "library and program see different variables", id);
}

static void *
worker (void *arg)
{
  int id = (int) (long) arg, i, bad = 0;

  pthread_mutex_lock (&lock);
  while (turn != id)
    pthread_cond_wait (&changed, &lock);
  check_fresh (id);
  address[id] = &initialized;
  M48 (SET)
  sprintf (aligned, "thread %d", id);
  memset (big, id + 1, sizeof big);
  for (i = 0; i < ROUNDS; ++i)
    {
      char name[24];

      initialized = zero = 1000 * id + i;
      real = initialized + 0.25;
      *tls_lib_address () = -initialized;
      pass_the_turn (id);
      check (initialized == 1000 * id + i && zero == initialized
             && real == initialized + 0.25, "value lost across a switch", id);
      check (tls_lib_value == -initialized,
             "library value lost across a switch", id);
      sprintf (name, "thread %d", id);
      check (strcmp (aligned, name) == 0 && big[0] == id + 1
             && big[sizeof big - 1] == id + 1, "array lost across a switch", id);
    }
  M48 (KEPT)
  check (bad == 0, "one of 48 variables lost its value", id);
  /* All threads are still alive here, so their variables are distinct.  */
  for (i = 0; i <= THREADS; ++i)
    check (i == id || address[i] != &initialized,
           "two threads share a variable", id);
  turn = (turn + 1) % THREADS;
  pthread_cond_broadcast (&changed);
  pthread_mutex_unlock (&lock);
  return NULL;
}

static void *
short_worker (void *arg)
{
  check_fresh (100);
  memset (big, 1, sizeof big);
  initialized = zero = tls_lib_value = 5;
  return arg;
}

int
main (void)
{
  pthread_t thread[THREADS];
  char *heap;
  long grown;
  int i;

  check_fresh (THREADS);
  address[THREADS] = &initialized;
  initialized = 4711;
  for (i = 0; i < THREADS; ++i)
    if (pthread_create (&thread[i], NULL, worker, (void *) (long) i) != 0)
      {
        printf ("tls: pthread_create failed\n");
        return 1;
      }
  for (i = 0; i < THREADS; ++i)
    pthread_join (thread[i], NULL);
  check (initialized == 4711, "main's value was overwritten", THREADS);

  heap = NULL;
  for (i = 0; i < 520; ++i)
    {
      if (i == 20)
        heap = (char *) sbrk (0);
      if (pthread_create (&thread[0], NULL, short_worker, NULL) != 0)
        {
          printf ("tls: pthread_create failed (thread %d)\n", i);
          return 1;
        }
      pthread_join (thread[0], NULL);
    }
  grown = (char *) sbrk (0) - heap;
  if (grown > 8 * 1024 * 1024)          /* a leak would be 32 MB */
    {
      printf ("tls: 500 threads leaked %ld bytes\n", grown);
      failures++;
    }
  if (failures)
    return 1;
  printf ("tls: ok\n");
  return 0;
}
#endif
