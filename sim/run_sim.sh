#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
sim_dir="${repo_root}/mk_sim/spi_link_two_fpga/sim/spi_link_two_fpga"
target="${SIM_TARGET:-sim}"

"${repo_root}/sim/sync_mk_sim_sources.sh" spi_link_two_fpga tb_spi_link_two_fpga.v
cd "${sim_dir}"
make find
exec make "${target}" "$@"
