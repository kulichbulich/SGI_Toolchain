# Source this file (bash or zsh) to put the IRIX cross toolchain on PATH:
#
#   . /path/to/irix-gcc-15.2.0-n32/env.sh
#
# Other shells: PATH=/path/to/irix-gcc-15.2.0-n32/bin:$PATH
#
# Sets IRIX_GCC_PREFIX (the toolchain root) and IRIX_SYSROOT (the IRIX 6.5
# headers and libraries the compiler uses).

_irix_env=${BASH_SOURCE:-$0}
IRIX_GCC_PREFIX=$(cd "$(dirname "$_irix_env")" && pwd)
IRIX_SYSROOT=$IRIX_GCC_PREFIX/sysroot
export IRIX_GCC_PREFIX IRIX_SYSROOT
case ":$PATH:" in
    *":$IRIX_GCC_PREFIX/bin:"*) ;;
    *) PATH=$IRIX_GCC_PREFIX/bin:$PATH; export PATH ;;
esac
unset _irix_env
