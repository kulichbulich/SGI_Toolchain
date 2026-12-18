/* -fprofile-generate on IRIX.  A child that ends with exit () must write its
   .gcda file (libgcov's __gcov_exit runs from .dtors through -fini
   __gcc_fini), and a second child must merge its counters into that file
   (libgcov locks it with fcntl, reads it back and adds).  GCOV_PREFIX and
   GCOV_PREFIX_STRIP put the file into a directory two levels below a fresh
   one, which libgcov has to create: without TARGET_POSIX_IO (patch 27) it
   could not, and skipped every file ("profiling:...:Skip").  The file name
   comes from the object file on the build host, so the directory is
   scanned for it.  */
#include <dirent.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <sys/wait.h>
#include <unistd.h>

static volatile int sink;
static char dir[64], sub1[80], sub2[96], gcda[256], env_prefix[112];
static char env_strip[] = "GCOV_PREFIX_STRIP=999";
static unsigned char first[65536], second[65536];

static int
work (int n)
{
  int i, s = 0;

  for (i = 0; i < n; ++i)
    s += (i % 3) ? i : -i;
  return s;
}

/* Run work () in a child that leaves through exit ().  */
static int
child (void)
{
  int status;
  pid_t pid = fork ();

  if (pid == 0)
    {
      sink = work (1000);
      exit (0);
    }
  if (pid < 0 || waitpid (pid, &status, 0) != pid)
    return -1;
  return WIFEXITED (status) && WEXITSTATUS (status) == 0 ? 0 : -1;
}

static int
find_gcda (void)
{
  DIR *d = opendir (sub2);
  struct dirent *e;
  int found = 0;

  if (!d)
    return 0;
  while (!found && (e = readdir (d)) != NULL)
    {
      size_t n = strlen (e->d_name);
      if (n > 5 && strcmp (e->d_name + n - 5, ".gcda") == 0)
        {
          sprintf (gcda, "%s/%s", sub2, e->d_name);
          found = 1;
        }
    }
  closedir (d);
  return found;
}

static long
slurp (unsigned char *buf)
{
  FILE *f = fopen (gcda, "rb");
  long n;

  if (!f)
    return -1;
  n = (long) fread (buf, 1, sizeof first, f);
  fclose (f);
  return n;
}

static int
check (void)
{
  long n1, n2;

  if (child () != 0)
    return printf ("pgo: first child failed\n"), 1;
  if (!find_gcda ())
    return printf ("pgo: no .gcda written at exit (directory %s %s)\n", sub2,
                   access (sub2, F_OK) == 0 ? "exists" : "not created"), 1;
  n1 = slurp (first);
  /* GCOV_DATA_MAGIC 'gcda', written in the target's byte order.  */
  if (n1 < 16 || memcmp (first, "gcda", 4) != 0)
    return printf ("pgo: bad .gcda (%ld bytes)\n", n1), 1;
  if (child () != 0)
    return printf ("pgo: second child failed\n"), 1;
  n2 = slurp (second);
  if (n2 != n1)
    return printf ("pgo: merged .gcda has %ld bytes, first %ld\n", n2, n1), 1;
  if (memcmp (first, second, n1) == 0)
    return printf ("pgo: second run not merged (file unchanged)\n"), 1;
  return 0;
}

int
main (void)
{
  int rc;

  sprintf (dir, "/tmp/pgo-check.%d", (int) getpid ());
  if (mkdir (dir, 0755) != 0)
    return printf ("pgo: cannot create %s\n", dir), 1;
  /* sub1 and sub2 are left for libgcov to create.  */
  sprintf (sub1, "%s/new", dir);
  sprintf (sub2, "%s/new/sub", dir);
  sprintf (env_prefix, "GCOV_PREFIX=%s", sub2);
  putenv (env_prefix);
  putenv (env_strip);

  rc = check ();
  if (rc == 0)
    printf ("pgo: ok\n");
  fflush (stdout);
  if (gcda[0])
    unlink (gcda);
  rmdir (sub2);
  rmdir (sub1);
  rmdir (dir);
  /* _exit: this process must not write its own profile into dir again.  */
  _exit (rc);
}
