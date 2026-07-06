#!/bin/sh
# Collect board-side run packages from checked-in sources and artifacts.

set -eu

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
REPO_ROOT=$(CDPATH= cd -- "$SCRIPT_DIR/.." && pwd)
DIST_DIR=${DIST_DIR:-"$REPO_ROOT/dist"}
TX_DIR="$DIST_DIR/tx_pynq_run_720x4"
RX_DIR="$DIST_DIR/rx_axu4evp_run_720x4"

mkdir -p "$TX_DIR" "$RX_DIR"

cp "$REPO_ROOT/pynq/pynq_spi_tx_control.py" "$TX_DIR/"
cp "$REPO_ROOT/pynq/pynq_spi_tx_control.ipynb" "$TX_DIR/"
cp "$REPO_ROOT/pynq/pynq_spi_timing_tests.py" "$TX_DIR/"
cp "$REPO_ROOT/pynq/run_tx_720x4_high_priority.sh" "$TX_DIR/"
cp "$REPO_ROOT/artifacts/tx/spi_link_tx_pynq.bit" "$TX_DIR/"
cp "$REPO_ROOT/artifacts/tx/spi_link_tx_pynq.hwh" "$TX_DIR/"
cp "$REPO_ROOT/artifacts/tx/spi_link_tx_pynq.ltx" "$TX_DIR/"

cp "$REPO_ROOT/linux/run_rx_dual_dma.py" "$RX_DIR/"
cp "$REPO_ROOT/linux/rx_dual_dma_contract.h" "$RX_DIR/"
cp "$REPO_ROOT/linux/run_rx_720x4_high_priority.sh" "$RX_DIR/"
cp "$REPO_ROOT/artifacts/rx/axu4evp/spi_link_rx_dual_dma_axu4evp.bit" "$RX_DIR/"
cp "$REPO_ROOT/artifacts/rx/axu4evp/spi_link_rx_dual_dma_axu4evp.hwh" "$RX_DIR/"

chmod +x "$TX_DIR/run_tx_720x4_high_priority.sh" "$RX_DIR/run_rx_720x4_high_priority.sh"

(
    cd "$TX_DIR"
    find . -maxdepth 1 -type f ! -name SHA256SUMS -print0 | sort -z | xargs -0 sha256sum > SHA256SUMS
)
(
    cd "$RX_DIR"
    find . -maxdepth 1 -type f ! -name SHA256SUMS -print0 | sort -z | xargs -0 sha256sum > SHA256SUMS
)

echo "TX package: $TX_DIR"
echo "RX package: $RX_DIR"
