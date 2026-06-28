#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
IVERILOG="${IVERILOG:-/home/lucas/tools/iverilog/usr/bin/iverilog}"
VVP="${VVP:-/home/lucas/tools/iverilog/usr/bin/vvp}"
IVL_LIB="${IVL_LIB:-/home/lucas/tools/iverilog/usr/lib/x86_64-linux-gnu/ivl}"
OUT="${OUT:-/tmp/tb_spi_link_dual_rx_dma.vvp}"

"$IVERILOG" -B "$IVL_LIB" -g2001 -Wall -o "$OUT" \
  "$REPO_ROOT/sim/axis_async_fifo_model.v" \
  "$REPO_ROOT/sim/tb_spi_link_dual_rx_dma.v" \
  "$REPO_ROOT/rtl/crc16_ccitt.v" \
  "$REPO_ROOT/rtl/rx_crc_checker.v" \
  "$REPO_ROOT/rtl/rx_packet_parser.v" \
  "$REPO_ROOT/rtl/rx_pattern_checker.v" \
  "$REPO_ROOT/rtl/spi_slave_phy.v" \
  "$REPO_ROOT/rtl/spi_master_phy.v" \
  "$REPO_ROOT/rtl/tx_packet_builder.v" \
  "$REPO_ROOT/rtl/tx_test_pattern_gen.v" \
  "$REPO_ROOT/rtl/tx_stat_counter.v" \
  "$REPO_ROOT/rtl/simple_reg_if.v" \
  "$REPO_ROOT/rtl/sync_sdp_byte_ram.v" \
  "$REPO_ROOT/rtl/spi_link_tx_fifo_auto_top.v" \
  "$REPO_ROOT/rtl/spi_link_tx_top.v" \
  "$REPO_ROOT/rtl/spi_link_rx_lane.v" \
  "$REPO_ROOT/rtl/rx_dual_packet_arbiter.v" \
  "$REPO_ROOT/rtl/spi_link_rx_dual_top.v"

"$VVP" -M "$IVL_LIB" "$OUT" "$@"
