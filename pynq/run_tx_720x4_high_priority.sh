#!/bin/sh
# Run the TX 720x4 flow with elevated scheduler priority on PYNQ Linux.

set -eu

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
cd "$SCRIPT_DIR"

if [ "$(id -u)" -ne 0 ] && command -v sudo >/dev/null 2>&1; then
    exec sudo -E "$0" "$@"
fi

PYTHON_BIN=${PYTHON_BIN:-python3}
CHRT_PRIORITY=${CHRT_PRIORITY:-80}
NICE_LEVEL=${NICE_LEVEL:--20}

if [ ! -f spi_link_tx_pynq.bit ] || [ ! -f spi_link_tx_pynq.hwh ]; then
    echo "Missing spi_link_tx_pynq.bit/.hwh in $SCRIPT_DIR" >&2
    exit 1
fi

run_with_priority() {
    if command -v chrt >/dev/null 2>&1 && command -v nice >/dev/null 2>&1; then
        exec chrt -f "$CHRT_PRIORITY" nice -n "$NICE_LEVEL" "$@"
    fi
    if command -v chrt >/dev/null 2>&1; then
        exec chrt -f "$CHRT_PRIORITY" "$@"
    fi
    if command -v nice >/dev/null 2>&1; then
        exec nice -n "$NICE_LEVEL" "$@"
    fi
    exec "$PYTHON_BIN" - "$CHRT_PRIORITY" "$NICE_LEVEL" "$@" <<'PY'
import os
import sys

priority = int(sys.argv[1])
nice_level = int(sys.argv[2])
cmd = sys.argv[3:]

try:
    os.sched_setscheduler(0, os.SCHED_FIFO, os.sched_param(priority))
    print("scheduler=SCHED_FIFO priority={}".format(priority), flush=True)
except Exception as exc:
    print("warning: failed to set SCHED_FIFO priority {}: {}".format(priority, exc),
          file=sys.stderr, flush=True)

try:
    os.nice(nice_level)
    print("nice_adjust={}".format(nice_level), flush=True)
except Exception as exc:
    print("warning: failed to adjust nice {}: {}".format(nice_level, exc),
          file=sys.stderr, flush=True)

os.execvp(cmd[0], cmd)
PY
}

run_with_priority "$PYTHON_BIN" ./pynq_spi_tx_control.py \
    --bitfile ./spi_link_tx_pynq.bit \
    --run-720x4 \
    --rounds 720 \
    --frames-per-round 4 \
    --payload-len 90 \
    --spi-clock-div 1 \
    --timeout-cfg 100000 \
    --per-packet-timeout-s 1.0 \
    --poll-interval-s 0.0001 \
    --deadline-ms 7.0 \
    --reset-before-run \
    --reset-sleep-s 0.001 \
    --progress-every 10 \
    "$@"
