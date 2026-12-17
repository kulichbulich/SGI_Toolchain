/* Links against IRIX libGL.so, which pulls in libGLcore.so with the
   undefined symbol gl_INTERPRET_END (defined by the graphics driver loaded
   at run time).  IRIX ld accepts that; GNU ld needs --allow-shlib-undefined,
   which the driver now passes for executables (patch 22).  Link test only.  */
#include <GL/gl.h>

int
main (void)
{
  return glGetError () != GL_NO_ERROR;
}
