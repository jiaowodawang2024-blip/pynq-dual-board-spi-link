# spi_link_rx_dual_top

## Current Intent

Top-level dual SPI RX core for the two-TX-to-one-RX experiment. It instantiates
two hardware-managed RX lanes and one packet arbiter, exposes a simple
register bus for bounded capture control/status, and outputs one AXI-Stream
record stream for DMA into DDR.

This is a new path and intentionally does not replace the existing single-lane
CPU-managed `spi_link_rx_top`.

## Interface

- Register bus: `reg_wr_en/reg_wr_addr/reg_wr_data` and
  `reg_rd_en/reg_rd_addr/reg_rd_data`.
- Lane pins: `spi0_*` and `spi1_*`.
- AXI-Stream master: 32-bit `m_axis_tdata`, `m_axis_tkeep`,
  `m_axis_tvalid/tready/tlast`.
- Main registers include control at `0x00`, status at `0x04`,
  `expected_records` at `0x08`, captured records at `0x0C`, AXI word count at
  `0x10`, per-lane status at `0x20/0x24`, and lane counters through `0x7C`.

## Timing and Reset

All logic is synchronous to `clk` with active-low reset. `CTRL_CLEAR` clears
lane FIFOs, counters, and the arbiter. `CTRL_CAPTURE_START` starts a bounded
capture using the programmed expected record count. `CTRL_CAPTURE_ABORT` stops
the run and clears lane/arbiter state.

## Verification Status

Local Icarus and Fujitsu VCS dual RX DMA simulations passed on 2026-06-22,
including a full `+FULL_720X4` VCS run with 2880 packets per lane, 5760 total
records, and 155520 AXI words.

## Open Questions

- Board-level timing and AXI DMA integration still need PC-B Vivado build and
  PYNQ hardware validation.
- Lane1 XDC uses Arduino GPIO[0..3] candidates from PYNQ-Z2 base constraints;
  physical wiring should be checked before programming hardware.

## Modification Log

### 2026-06-23

- Changed the dual RX default payload/queue sizing to `MAX_PAYLOAD_LEN=96` and
  `FIFO_DEPTH=2` to match the per-lane two-slot packet buffer used for the
  current 90-byte payload timing try-run.
- Local Icarus dual RX DMA checks passed with the default 8 packets/lane,
  `+AXIS_BACKPRESSURE`, and `+PACKETS_PER_LANE=32`.

### 2026-06-22

- Added dual RX core with two lane instances, bounded capture registers,
  per-lane counters, AXI-Stream output, and live status outputs for wrapper
  LEDs.
- Verified with local Icarus and Fujitsu VCS dual RX DMA simulations.
