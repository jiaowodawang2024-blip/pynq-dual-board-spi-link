# pynq_spi_link_tx_top

## Current Intent

PYNQ/AXI-Lite wrapper for the two-FPGA SPI link TX demo. It lets the Zynq PS
control TX core registers from Python MMIO instead of VIO.

## Interface

Standard AXI-Lite slave ports `S_AXI_*` with 32-bit data and 8-bit byte
offsets. SPI TX pins are exported as `spi_cs_n`, `spi_sclk`, `spi_mosi`, and
`spi_miso`. Four LED outputs mirror status bits.

## Timing and Reset

All logic uses `S_AXI_ACLK` and active-low `S_AXI_ARESETN`. AXI writes become
one-cycle `reg_wr_en` pulses. AXI reads issue one-cycle `reg_rd_en` pulses and
return data one cycle later through AXI read response.

## Verification Status

2026-07-02: Wrapper compile is covered by the dual-lane RX DMA Icarus
regression after switching the instantiated TX core back to
`spi_link_tx_top`. The default, drift/stress, and full 720x4 runs all printed
`PASS`.

2026-07-02: Vivado 2020.1 rebuilt the TX PYNQ module-reference OOC DCP with
the CPU-managed `spi_link_tx_top` hierarchy and implemented the 200 MHz PYNQ
TX design. The BD/HWH clock guard confirmed `S_AXI_ACLK` at 200 MHz, but the
routed implementation missed setup timing (`WNS=-0.864 ns`, `TNS=-57.089 ns`,
228 failing endpoints), so the export guard blocked copying a new board
artifact to the PYNQ directory.

2026-05-31: Icarus Verilog compile check passed for `pynq_spi_link_tx_top`
with its TX core dependencies. The existing two-FPGA RTL simulation still
prints `PASS`; board VIO wrappers are excluded from pure Icarus builds because
`vio_0` is a Vivado IP.

2026-05-31: Recompiled after fixing AXI-Lite read latency for the synchronous
core register bus.

2026-06-24: Wrapper compile passed after switching the instantiated TX core to
`spi_link_tx_fifo_auto_top`. The focused FIFO-only simulation
`sim/run_tx_fifo_auto_sim.sh` also passed.

## Open Questions

- None recorded.

## Modification Log

### 2026-07-02

- Restored the PYNQ TX wrapper to instantiate CPU-managed `spi_link_tx_top`
  instead of the FIFO-only timing-experiment `spi_link_tx_fifo_auto_top`.
- Kept the AXI-Lite/MMIO register interface and software-visible CLI/control
  flow unchanged.
- Added a Vivado fallback OOC DCP rebuild flow for the existing
  `E:/Xilinx_old` TX project and strengthened the implementation script so
  generated bitstreams are not exported unless routed timing is clean.

### 2026-06-24

- Switched the implemented PYNQ TX hierarchy from `spi_link_tx_top` to
  `spi_link_tx_fifo_auto_top` for the FIFO-only timing experiment.
- The legacy TX core remains in the source tree for reference and regression,
  but is no longer instantiated by this wrapper.

### 2026-06-14

- Added a wrapper-level `ila_0` instance for PYNQ board debug. The probe map is
  SPI pins plus TX status low/high bytes and AXI register read/write pulses.
- Kept the existing TX core `ila_tx_ack` untouched; this wrapper ILA gives a
  board-level trigger surface around Python/MMIO control.
- Verified with local Icarus compile using temporary `ila_0` and `ila_tx_ack`
  stubs.

### 2026-05-31

- Added AXI-Lite to simplified-register-bus wrapper for PYNQ Python control.
- Added live TX status debug output connection for wrapper LEDs.
- Added a second-cycle read capture stage so MMIO reads return the requested
  register instead of the previous register's data.
