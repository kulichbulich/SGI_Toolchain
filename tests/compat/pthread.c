/* Patch 26: -pthread.  The driver rejected it before.  This program is built
   with -pthread and no -lpthread, and without -pthread as a control.

   The IRIX headers make errno per-thread ((*__oserror()), a word in the
   thread's PRDA) only under _SGI_MP_SOURCE or POSIX 1003.1c; otherwise it
   is the global int.  <pthread.h> defines _SGI_MP_SOURCE and, in C,
   re-#defines errno itself, so the file to worry about is one that does not
   include <pthread.h>: library code that only checks errno.  The functions
   above the #include <pthread.h> below stand for such a file.

   IRIX libpthread saves a thread's error with oserror() when it switches
   threads and restores it with setoserror(), which writes the global errno
   too.  So an errno that libc set survives a switch even in the global
   variable (o2r10k: 2000 switches, nothing lost).  An errno the program
   sets itself, as in errno = 0 before strtol(), does not: only the global
   gets it, and the next switch restores the per-thread word over it.  The
   test checks both.

   Two threads hand the turn to each other (mutex + condition variable)
   between setting errno and reading it.  sched_yield would not do: IRIX's
   does not switch process-scope threads.  Nothing spins, and the threads
   keep the default scope and policy: a busy-wait variant with
   PTHREAD_SCOPE_SYSTEM threads hung an O2.  */
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

/* --- "library" code: no <pthread.h> above this line --- */

static int *
errno_location (void)
{
  return &errno;
}

static void let_the_other_thread_run (int id);

/* errno set by libc.  */
static int
fail_and_get_errno (int id)
{
  if (id == 0)
    close (-1);                 /* EBADF */
  else
    open ("/nonexistent/sgi-toolchain-pthread-test", O_RDONLY); /* ENOENT */
  let_the_other_thread_run (id);
  return errno;
}

/* errno set by the program.  */
static int
set_and_get_errno (int id)
{
  errno = id == 0 ? 0 : ERANGE;
  let_the_other_thread_run (id);
  return errno;
}

/* --- threaded program --- */
#include <pthread.h>

#define ROUNDS 2000

static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t changed = PTHREAD_COND_INITIALIZER;
static int turn, finished[2], switches[2], lost_libc[2], lost_own[2];
static int *errno_address[2];

static void
wait_for_turn (int id)
{
  while (turn != id && !finished[1 - id])
    pthread_cond_wait (&changed, &lock);
}

/* Give the turn to the other thread and wait until it comes back.  */
static void
let_the_other_thread_run (int id)
{
  pthread_mutex_lock (&lock);
  if (!finished[1 - id])
    {
      turn = 1 - id;
      pthread_cond_broadcast (&changed);
      wait_for_turn (id);
      switches[id]++;
    }
  pthread_mutex_unlock (&lock);
}

static void *
worker (void *arg)
{
  int id = (int) (long) arg, i;
  int libc_errno = id == 0 ? EBADF : ENOENT, own_errno = id == 0 ? 0 : ERANGE;

  errno_address[id] = errno_location ();
  pthread_mutex_lock (&lock);
  wait_for_turn (id);
  pthread_mutex_unlock (&lock);
  for (i = 0; i < ROUNDS; ++i)
    {
      if (fail_and_get_errno (id) != libc_errno)
        lost_libc[id]++;
      if (set_and_get_errno (id) != own_errno)
        lost_own[id]++;
    }
  pthread_mutex_lock (&lock);
  finished[id] = 1;
  turn = 1 - id;
  pthread_cond_broadcast (&changed);
  pthread_mutex_unlock (&lock);
  return NULL;
}

int
main (void)
{
  pthread_t thread[2];
  int i;

  for (i = 0; i < 2; ++i)
    if (pthread_create (&thread[i], NULL, worker, (void *) (long) i) != 0)
      {
        printf ("pthread: pthread_create failed\n");
        return 1;
      }
  for (i = 0; i < 2; ++i)
    pthread_join (thread[i], NULL);
  /* Not a test: IRIX keeps a thread's errno in the PRDA, a private page
     at one fixed address (0x200000), so &errno is the same in every
     thread.  */
  if (getenv ("PTHREAD_TEST_VERBOSE"))
    printf ("pthread: &errno main %p, threads %p %p; switches %d %d; "
            "lost: set by libc %d %d, by the program %d %d\n",
            (void *) errno_location (), (void *) errno_address[0],
            (void *) errno_address[1], switches[0], switches[1],
            lost_libc[0], lost_libc[1], lost_own[0], lost_own[1]);
  if (switches[0] + switches[1] < ROUNDS)
    {
      printf ("pthread: the threads did not alternate\n");
      return 1;
    }
  if (lost_libc[0] + lost_libc[1] + lost_own[0] + lost_own[1])
    {
      printf ("pthread: errno lost across a thread switch\n");
      return 1;
    }
  printf ("pthread: ok\n");
  return 0;
}
