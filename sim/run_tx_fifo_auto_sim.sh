#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
IVERILOG="${IVERILOG:-/home/lucas/tools/iverilog/usr/bin/iverilog}"
VVP="${VVP:-/home/lucas/tools/iverilog/usr/bin/vvp}"
IVL_LIB="${IVL_LIB:-/home/lucas/tools/iverilog/usr/lib/x86_64-linux-gnu/ivl}"
OUT="${OUT:-/tmp/tb_spi_link_tx_fifo_auto.vvp}"

"$IVERILOG" -B "$IVL_LIB" -g2001 -Wall -o "$OUT" \
  "$REPO_ROOT/sim/tb_spi_link_tx_fifo_auto.v" \
  "$REPO_ROOT/rtl/crc16_ccitt.v" \
  "$REPO_ROOT/rtl/sync_sdp_byte_ram.v" \
  "$REPO_ROOT/rtl/simple_reg_if.v" \
  "$REPO_ROOT/rtl/spi_master_phy.v" \
  "$REPO_ROOT/rtl/tx_stat_counter.v" \
  "$REPO_ROOT/rtl/spi_link_tx_fifo_auto_top.v"

"$VVP" -M "$IVL_LIB" "$OUT" "$@"
