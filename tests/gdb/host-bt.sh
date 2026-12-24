#!/bin/bash
# host-bt.sh <gdb> <program>: GDB's backtrace at bt_stop in a MIPS N32 program
# built from bt.c, which ministub.py interprets.  check.sh compares the output.
#
# "set mips abi n64": the target has 64-bit registers. With the program's own
# N32 ABI GDB would make the pointer-typed ones of the iris stub (pc) 32 bits
# wide and misread the register packet. Debug info and memory stay N32.
set -u
here=$(cd "$(dirname "$0")" && pwd)
port=$(mktemp -u "${TMPDIR:-/tmp}/ministub.XXXXXX")
python3 "$here/ministub.py" "$2" "$port" &
stub=$!
for _ in $(seq 100); do test -s "$port" && break; sleep 0.1; done
timeout 60 "$1" -batch -nx -ex 'set width 0' -ex 'set print entry-values no' \
    -ex 'set architecture mips:isa64' -ex 'set endian big' -ex 'set mips abi n64' \
    -ex "target remote 127.0.0.1:$(cat "$port")" \
    -ex 'break bt_stop' -ex 'continue' -ex 'bt' -ex 'kill' "$2" 2>&1
kill $stub 2>/dev/null
wait $stub 2>/dev/null
rm -f "$port"
