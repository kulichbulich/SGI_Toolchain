/* Patch 25: -rdynamic exports the program's own functions, so dlsym on the
   program handle finds them (CMake's Linux platform files pass -rdynamic).  */
#include <dlfcn.h>
#include <stdio.h>

int
rdynamic_probe (int x)
{
  return x * 3;
}

int
main (void)
{
  void *self = dlopen (0, RTLD_LAZY);
  int (*f) (int);

  if (!self)
    {
      printf ("rdynamic: dlopen: %s\n", dlerror ());
      return 1;
    }
  f = (int (*) (int)) dlsym (self, "rdynamic_probe");
  printf ("rdynamic: %s\n", f && f (14) == 42 ? "ok" : "FAIL");
  return !(f && f (14) == 42);
}
