#!/bin/bash
# Runs lawbreaker under volamos --gdbserver, and gdb through the session in
# README.md: a breakpoint where the sanitizer report in check.out says, the
# backtrace and the instruction there.

set -euo pipefail

if [ $# -ne 2 ]; then
    echo "usage: $0 <volamos> <gdb>" >&2
    exit 1
fi
volamos=$1
gdb=$2

# Where the report puts the first violation, such as "(at _main+0xa)".
# gdb's name for the C function has no underscore.
where=$(sed -n 's/.*(at _\([A-Za-z_0-9]*+0x[0-9a-f]*\)).*/\1/p' check.out | sed -n 1p)
if [ -z "$where" ]; then
    echo "no location in check.out" >&2
    exit 1
fi

# With port 0, volamos picks a free port, and says which on stderr.
"$volamos" --sanitize-lowmem --gdbserver 0 lawbreaker 2> volamos.err &
pid=$!

port=
for _ in $(seq 50); do
    port=$(sed -n 's/.*waiting for gdb on .*:\([0-9]*\)$/\1/p' volamos.err)
    if [ -n "$port" ]; then
        break
    fi
    sleep 0.1
done

if [ -z "$port" ]; then
    kill "$pid"
    echo "volamos did not start" >&2
    exit 1
fi

"$gdb" -q -batch -nx \
    -ex "target remote :$port" \
    -ex "break *($where)" \
    -ex continue \
    -ex backtrace \
    -ex 'x/i $pc' \
    -ex detach \
    lawbreaker

# The program runs to its end, and volamos exits with 99 for the violations.
status=0
wait "$pid" || status=$?
if [ "$status" -ne 99 ]; then
    echo "volamos exited with $status, not 99" >&2
    exit 1
fi
