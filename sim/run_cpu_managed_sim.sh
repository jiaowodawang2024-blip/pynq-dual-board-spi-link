#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
build_dir="${repo_root}/build/sim"
iverilog_bin="${IVERILOG:-iverilog}"
vvp_bin="${VVP:-vvp}"

mkdir -p "${build_dir}"

"${iverilog_bin}" -g2001 -Wall \
  -o "${build_dir}/tb_spi_link_arq_cpu_managed.vvp" \
  "${repo_root}/sim/tb_spi_link_arq_cpu_managed.v" \
  "${repo_root}/rtl/crc16_ccitt.v" \
  "${repo_root}/rtl/rx_ack_generator.v" \
  "${repo_root}/rtl/rx_crc_checker.v" \
  "${repo_root}/rtl/rx_packet_parser.v" \
  "${repo_root}/rtl/rx_pattern_checker.v" \
  "${repo_root}/rtl/rx_stat_counter.v" \
  "${repo_root}/rtl/simple_reg_if.v" \
  "${repo_root}/rtl/spi_link_rx_top.v" \
  "${repo_root}/rtl/spi_link_tx_top.v" \
  "${repo_root}/rtl/spi_master_phy.v" \
  "${repo_root}/rtl/spi_slave_phy.v" \
  "${repo_root}/rtl/tx_packet_builder.v" \
  "${repo_root}/rtl/tx_stat_counter.v" \
  "${repo_root}/rtl/tx_test_pattern_gen.v"

(
  cd "${build_dir}"
  "${vvp_bin}" ./tb_spi_link_arq_cpu_managed.vvp
)
