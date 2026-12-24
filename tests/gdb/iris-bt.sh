#!/bin/bash
# iris-bt.sh <gdb> <program> <irix-sh.py> <command on IRIX>
# GDB's backtrace at bt_stop on IRIX, through the GDB stub of the iris emulator
# (iris --gdb-port 1234; the CPU waits for "start" on the monitor port 8888).
#
# The stub debugs the whole machine and knows no processes: a breakpoint
# address must not occur in another program, so link bt.c away from the usual
# 0x10000000, e.g. with -Wl,-Ttext-segment=0x28000000. For "set mips abi n64"
# see host-bt.sh. Kill a hanging GDB with SIGINT only; the stub keeps the
# state of a connection that was cut.
set -u
gdb=$1 program=$2 irix_sh=$3 command=$4
log=$(mktemp)
"$gdb" -batch -nx -ex 'set remotetimeout 60' -ex 'set width 0' -ex 'set print entry-values no' \
    -ex 'set architecture mips:isa64' -ex 'set endian big' -ex 'set mips abi n64' \
    -ex 'set mips mask-address off' -ex 'set heuristic-fence-post 0' \
    -ex 'target remote 127.0.0.1:1234' -ex 'break bt_stop' -ex 'echo READY\n' \
    -ex 'continue' -ex 'bt' -ex 'delete' -ex 'detach' "$program" >"$log" 2>&1 &
gdb_pid=$!
for _ in $(seq 80); do grep -q READY "$log" && break; sleep 0.5; done
sleep 1
python3 "$irix_sh" --timeout 60 run "$command" >"$log.guest" 2>&1 &
guest_pid=$!
for _ in $(seq 45); do kill -0 $gdb_pid 2>/dev/null || break; sleep 1; done
kill -INT $gdb_pid 2>/dev/null
wait $gdb_pid
# detach leaves the CPU stopped
(printf 'start\n'; sleep 1) | timeout 3 nc 127.0.0.1 8888 >/dev/null
wait $guest_pid
grep -E '^#|rror|SIGINT|Backtrace' "$log"
echo "guest: $(tail -1 "$log.guest")"
rm -f "$log" "$log.guest"
