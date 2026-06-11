# fpga_rx_board_top

## Current Intent

Vivado board wrapper for FPGA-B/RX validation. It instantiates `vio_0`, `ila_0`,
and `spi_link_rx_top`, with VIO driving the simplified register bus and ILA
observing board-level SPI pins plus RX internal byte/ACK events.

## Interface

Board ports: `clk`, `rst_n`, RX SPI pins, and four LED outputs. VIO mapping:
`probe_in0[31:0]=reg_rd_data`, `probe_out0=reg_wr_en`,
`probe_out1[7:0]=reg_wr_addr`, `probe_out2[31:0]=reg_wr_data`,
`probe_out3=reg_rd_en`, `probe_out4[7:0]=reg_rd_addr`. ILA mapping:
`probe0=spi_cs_n`, `probe1=spi_sclk`, `probe2=spi_mosi`,
`probe3=spi_miso`, `probe4=dbg_rx_valid`, `probe5[7:0]=dbg_rx_data`,
`probe6=dbg_packet_done`, `probe7=dbg_ack_valid`,
`probe8[7:0]=dbg_ack_data`.

## Timing and Reset

All logic uses `clk` and active-low `rst_n`. VIO and ILA must be generated in
the same clock domain.

## Verification Status

Icarus Verilog compile check with a local `vio_0` stub passed on 2026-05-31.
Copied to `/mnt/e/Xilinx/rtl/fpga_rx_board_top.v`. Matching TX wrapper change:
`mark_debug` attributes were removed to avoid extra debug hub generation during
bring-up. Recompiled with local `vio_0`/`ila_0` stubs after expanding ILA
probes.

## Open Questions

- None recorded.

## Modification Log

### 2026-05-31

- Added RX board wrapper with VIO register-bus control and debug-marked SPI/reg
  wires.
- Removed `mark_debug` attributes to keep the board wrapper VIO-only for the
  first implementation pass.
- Instantiated `ila_0` for direct capture of RX-side SPI pins during two-board
  bring-up.
- Expanded `ila_0` to capture RX internal `rx_valid/rx_data/packet_done` and
  `ack_valid/ack_data`.
