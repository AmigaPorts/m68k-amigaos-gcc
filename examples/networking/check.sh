#!/bin/bash
# Runs each runtime's echoserver under volamos --net=loopback, sends it a line
# from the echoclient of each runtime, and stops it with Ctrl-C (SIGINT).
# Fails unless every client gets its line back and every server exits with 0.

set -euo pipefail

if [ $# -lt 2 ]; then
    echo "usage: $0 <volamos> <runtime>..." >&2
    exit 1
fi
volamos=$1
shift
runtimes=("$@")
expected="Hello from echoclient!"

# The server running now, if any: stopped and reaped however the script
# exits.
pid=
cleanup() {
    if [ -n "$pid" ]; then
        kill "$pid" 2>/dev/null || true
        wait "$pid" 2>/dev/null || true
    fi
}
trap cleanup EXIT

running() {
    jobs -rp | grep -qx "$1"
}

for server in "${runtimes[@]}"; do
    # With port 0, the server picks a free port, and says which.
    : > server.out
    "$volamos" --net=loopback "./echoserver-$server" localhost 0 > server.out &
    pid=$!

    port=
    for _ in $(seq 50); do
        port=$(sed -n 's/^listening on .* port \([0-9]*\)$/\1/p' server.out)
        if [ -n "$port" ]; then
            break
        fi
        sleep 0.1
    done
    if [ -z "$port" ]; then
        echo "echoserver-$server did not start" >&2
        exit 1
    fi

    for client in "${runtimes[@]}"; do
        if ! reply=$(timeout 10 "$volamos" --net=loopback "./echoclient-$client" localhost "$port"); then
            echo "echoserver-$server, echoclient-$client: failed: $reply" >&2
            exit 1
        fi
        echo "echoserver-$server, echoclient-$client: $reply"
        if [ "$reply" != "$expected" ]; then
            echo "expected: $expected" >&2
            exit 1
        fi
    done

    # Ctrl-C, then at most 10 seconds for the server to exit.
    kill -INT "$pid"
    for _ in $(seq 100); do
        if ! running "$pid"; then
            break
        fi
        sleep 0.1
    done
    if running "$pid"; then
        echo "echoserver-$server did not stop on Ctrl-C" >&2
        exit 1
    fi
    status=0
    wait "$pid" || status=$?
    pid=
    cat server.out
    if [ "$status" -ne 0 ]; then
        echo "echoserver-$server exited with $status" >&2
        exit 1
    fi
    grep -qx "echoserver: served ${#runtimes[@]} clients" server.out
done
