# pynq_axis_test_source_dma_top

## Current Intent

Diagnostic PYNQ wrapper for isolating AXI DMA S2MM timing at 200 MHz. It keeps
the same AXI-Lite, AXI-Stream, SPI, and LED port shape as
`pynq_spi_link_rx_dual_dma_top`, but replaces the dual RX SPI parser/arbiter
with a constant one-word AXI-Stream packet source.

This module is for timing-only try-runs and should not replace the normal RX
overlay RTL.

## Interface

- AXI-Lite slave interface `S_AXI_*` for simple control/status reads.
- AXI-Stream master interface `M_AXIS_TDATA/TKEEP/TVALID/TREADY/TLAST`.
- SPI input pins are accepted only to preserve the overlay pin shape.
- SPI MISO outputs are tied low.
- LEDs expose source enable, packet counter bit, AXIS valid, and DMA ready.

## Timing and Reset

All AXI-Lite logic is synchronous to `S_AXI_ACLK` with active-low
`S_AXI_ARESETN`. `M_AXIS_TDATA` is constant, `M_AXIS_TKEEP` is `4'hF`,
`M_AXIS_TLAST` is constant high, and `M_AXIS_TVALID` is driven only by the
`source_enable_q` control bit. The source defaults to enabled after reset.

## Verification Status

Added for a 200 MHz RX DMA isolation try-run on 2026-06-23.

- Local Icarus syntax check passed for the configurable packet source.
- Local Icarus syntax check passed after simplifying to constant one-word AXIS.
- PC-B Vivado 2022.2 200 MHz timing-only try-run completed through routed
  reports with the same DMA/PS/clock/interconnect configuration as the RX dual
  DMA try-run.
- Constant-source result: `clk_fpga_0` period 5.000 ns, WNS `-1.111 ns`, TNS
  `-42.133 ns`, 187 failing endpoints, fully routed. Worst path is AXI DMA
  S2MM datamover `sig_btt_cntr_dup_reg[1]` to `sig_btt_eq_0_reg`, with data
  path delay 6.042 ns, 11 logic levels, logic/route split about 53/47.
- Focused DMA path `sig_max_first_increment_reg[1]` to `sig_btt_eq_0_reg`
  remains violated at `-1.073 ns`, data path delay 6.040 ns, 11 logic levels.

## Open Questions

- If the AXI DMA internal `sig_max_first_increment` to `sig_btt_eq_0` path
  still fails timing with this source, treat the AXI DMA/BD configuration as
  the primary 200 MHz bottleneck.
- If that path disappears, compare placement/utilization against the full RX
  design to quantify RX RTL placement/interface pressure on the DMA.

## Modification Log

### 2026-06-23

- Created minimal AXIS packet source with preserved PYNQ RX DMA wrapper port
  shape for 200 MHz timing-only isolation.
- Simplified the diagnostic source to constant one-word AXIS output after the
  first configurable-source run exposed its own packet-length/TLAST comparator
  as the overall worst path.
