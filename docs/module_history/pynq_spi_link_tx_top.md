# pynq_spi_link_tx_top

## Current Intent

PYNQ/AXI-Lite wrapper for the two-FPGA SPI link TX demo. It lets the Zynq PS
control `spi_link_tx_top` registers from Python MMIO instead of VIO.

## Interface

Standard AXI-Lite slave ports `S_AXI_*` with 32-bit data and 8-bit byte
offsets. SPI TX pins are exported as `spi_cs_n`, `spi_sclk`, `spi_mosi`, and
`spi_miso`. Four LED outputs mirror status bits.

## Timing and Reset

All logic uses `S_AXI_ACLK` and active-low `S_AXI_ARESETN`. AXI writes become
one-cycle `reg_wr_en` pulses. AXI reads issue one-cycle `reg_rd_en` pulses and
return data one cycle later through AXI read response.

## Verification Status

2026-05-31: Icarus Verilog compile check passed for `pynq_spi_link_tx_top`
with its TX core dependencies. The existing two-FPGA RTL simulation still
prints `PASS`; board VIO wrappers are excluded from pure Icarus builds because
`vio_0` is a Vivado IP.

2026-05-31: Recompiled after fixing AXI-Lite read latency for the synchronous
core register bus.

## Open Questions

- None recorded.

## Modification Log

### 2026-05-31

- Added AXI-Lite to simplified-register-bus wrapper for PYNQ Python control.
- Added live TX status debug output connection for wrapper LEDs.
- Added a second-cycle read capture stage so MMIO reads return the requested
  register instead of the previous register's data.
