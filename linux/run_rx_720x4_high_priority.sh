#!/bin/sh
# Run the AXU4EV-P RX dual-DMA 720x4 capture with elevated scheduler priority.

set -eu

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
cd "$SCRIPT_DIR"

if [ "$(id -u)" -ne 0 ] && command -v sudo >/dev/null 2>&1; then
    exec sudo -E "$0" "$@"
fi

PYTHON_BIN=${PYTHON_BIN:-python3}
CHRT_PRIORITY=${CHRT_PRIORITY:-80}
NICE_LEVEL=${NICE_LEVEL:--20}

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

run_with_priority "$PYTHON_BIN" ./run_rx_dual_dma.py \
    --check-iomem \
    --lanes 0,1 \
    --rounds 720 \
    --frames-per-round 4 \
    --payload-len 90 \
    "$@"
