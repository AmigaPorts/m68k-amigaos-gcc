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

for server in "${runtimes[@]}"; do
    # With port 0, the server picks a free port, and says which.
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
        kill "$pid"
        echo "echoserver-$server did not start" >&2
        exit 1
    fi

    for client in "${runtimes[@]}"; do
        reply=$(timeout 10 "$volamos" --net=loopback "./echoclient-$client" localhost "$port")
        echo "echoserver-$server, echoclient-$client: $reply"
        if [ "$reply" != "$expected" ]; then
            kill "$pid"
            echo "expected: $expected" >&2
            exit 1
        fi
    done

    kill -INT "$pid"
    status=0
    wait "$pid" || status=$?
    cat server.out
    if [ "$status" -ne 0 ]; then
        echo "echoserver-$server exited with $status" >&2
        exit 1
    fi
    grep -qx "echoserver: served ${#runtimes[@]} clients" server.out
done
