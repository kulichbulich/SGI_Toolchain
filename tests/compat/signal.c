/* patches/sysroot/03: in C23 (GCC's default since 15) the IRIX headers
   declared signal handlers as void (*)(void), and signal (SIGINT, handler)
   with the POSIX handler void handler (int) did not compile.  */
#include <signal.h>
#include <stdio.h>

static volatile sig_atomic_t got;

static void
handler (int sig)
{
  got = sig;
}

int
main (void)
{
  struct sigaction sa;

  if (signal (SIGUSR1, handler) == SIG_ERR)
    return 1;
  raise (SIGUSR1);
  if (got != SIGUSR1)
    return 2;
  sigemptyset (&sa.sa_mask);
  sa.sa_flags = 0;
  sa.sa_handler = handler;
  if (sigaction (SIGUSR2, &sa, 0) != 0)
    return 3;
  raise (SIGUSR2);
  printf ("signal: %s\n", got == SIGUSR2 ? "ok" : "FAIL");
  return got != SIGUSR2;
}
