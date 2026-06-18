# fpga_tx_board_top

## Current Intent

Vivado board wrapper for FPGA-A/TX validation. It instantiates `vio_0`,
`ila_0`, and `spi_link_tx_top`, with VIO driving the simplified register bus
and ILA observing board-level SPI pins plus TX status during bring-up.

## Interface

Board ports: `clk`, `rst_n`, TX SPI pins, and four LED outputs. VIO mapping:
`probe_in0[31:0]=reg_rd_data`, `probe_out0=reg_wr_en`,
`probe_out1[7:0]=reg_wr_addr`, `probe_out2[31:0]=reg_wr_data`,
`probe_out3=reg_rd_en`, `probe_out4[7:0]=reg_rd_addr`.

ILA mapping uses the existing 9-probe `ila_0` shape:
`probe0=spi_cs_n`, `probe1=spi_sclk`, `probe2=spi_mosi`,
`probe3=spi_miso`, `probe4=core_debug_status[0]`,
`probe5[7:0]=core_debug_status[7:0]`, `probe6=reg_wr_en`,
`probe7=reg_rd_en`, `probe8[7:0]=core_debug_status[15:8]`.

## Timing and Reset

All wrapper logic uses `clk` and active-low `rst_n`. A small payload byte
counter feeds the current `spi_link_tx_top` payload-stream interface and
increments when `tx_payload_ready` is asserted.

## Verification Status

2026-06-14: Added TX board-level `ila_0` and updated the wrapper to match the
current TX core payload/debug-status ports. Ran local Icarus syntax checks with
temporary `vio_0`, `ila_0`, and `ila_tx_ack` stubs for both root and
`pynq-dual-board-spi-link` RTL copies; both compiled successfully.

## Open Questions

- The Vivado project must include a matching `ila_0` IP with probe widths
  1/1/1/1/1/8/1/1/8.

## Modification Log

### 2026-06-14

- Added `ila_0` to TX board wrapper for board-level SPI/status capture.
- Updated `spi_link_tx_top` instantiation for the current payload stream and
  `debug_status` ports.
- Added the TX board wrapper to the nested project RTL mirror.
