#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CASE_TIMEOUT="${CASE_TIMEOUT:-20s}"

rx_phases=(0 500 1000 1500 2000 2500 3000 3500 4000 4500)
tx1_phases=(0 1250 2500 3750)
dma_phases=(0 1667 3333 5000)

case_idx=0
for rx_phase in "${rx_phases[@]}"; do
  tx1_phase="${tx1_phases[$((case_idx % ${#tx1_phases[@]}))]}"
  dma_phase="${dma_phases[$((case_idx % ${#dma_phases[@]}))]}"
  echo "SWEEP case=${case_idx} RX_PHASE_PS=${rx_phase} TX1_PHASE_PS=${tx1_phase} DMA_PHASE_PS=${dma_phase}"
  if ! timeout "$CASE_TIMEOUT" "$SCRIPT_DIR/run_dual_rx_dma_sim.sh" \
    +RX_PHASE_PS="${rx_phase}" \
    +TX1_PHASE_PS="${tx1_phase}" \
    +DMA_PHASE_PS="${dma_phase}"; then
    echo "SWEEP_FAIL case=${case_idx} RX_PHASE_PS=${rx_phase} TX1_PHASE_PS=${tx1_phase} DMA_PHASE_PS=${dma_phase}"
    exit 1
  fi
  case_idx=$((case_idx + 1))
done

echo "SWEEP_PASS cases=${case_idx}"
