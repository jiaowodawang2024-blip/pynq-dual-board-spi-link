#!/usr/bin/env bash
set -euo pipefail

if [ "$#" -ne 2 ]; then
  echo "Usage: $0 <mk_sim_project_name> <testbench_file>" >&2
  exit 2
fi

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
project_name="$1"
testbench_file="$2"
project_dir="${repo_root}/mk_sim/${project_name}"
src_dir="${project_dir}/src/${project_name}"
sim_dir="${project_dir}/sim/${project_name}"

rtl_files=(
  crc16_ccitt.v
  rx_ack_generator.v
  rx_crc_checker.v
  rx_packet_parser.v
  rx_pattern_checker.v
  rx_stat_counter.v
  simple_reg_if.v
  spi_link_rx_top.v
  sync_sdp_byte_ram.v
  spi_link_tx_fifo_auto_top.v
  spi_link_tx_top.v
  spi_master_phy.v
  spi_slave_phy.v
  tx_packet_builder.v
  tx_stat_counter.v
  tx_test_pattern_gen.v
)

mkdir -p "${src_dir}" "${sim_dir}"
rm -f "${src_dir}/${project_name}.v" "${sim_dir}/sim_${project_name}.v"

for rtl_file in "${rtl_files[@]}"; do
  cp "${repo_root}/rtl/${rtl_file}" "${src_dir}/${rtl_file}"
done

cp "${repo_root}/sim/${testbench_file}" "${sim_dir}/${testbench_file}"
