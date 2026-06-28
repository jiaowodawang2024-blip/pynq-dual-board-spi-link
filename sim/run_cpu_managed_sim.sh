#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
sim_dir="${repo_root}/mk_sim/spi_link_cpu_managed_arq/sim/spi_link_cpu_managed_arq"
target="${SIM_TARGET:-sim}"

"${repo_root}/sim/sync_mk_sim_sources.sh" spi_link_cpu_managed_arq tb_spi_link_arq_cpu_managed.v
cd "${sim_dir}"
make find
exec make "${target}" "$@"
