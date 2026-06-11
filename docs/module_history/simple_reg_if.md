# simple_reg_if

## Current Intent

Minimal memory-mapped register helper. The root demo version supports the
two-FPGA SPI link TX/RX register maps with write-one-pulse control, TX config
registers, and read muxing for status/stat counters.

## Interface

Register bus: `reg_wr_en`, `reg_wr_addr`, `reg_wr_data`, `reg_rd_en`,
`reg_rd_addr`, and `reg_rd_data`. `IS_TX` selects TX config/status map or RX
status-only map.

## Timing and Reset

All registers are synchronous to `clk` with active-low reset. Command pulses are
asserted for one clock after writes to `CTRL`.

## Verification Status

Covered by `tb/tb_spi_packet_tx_engine.v`; Icarus simulation PASS on
2026-05-28. Root two-FPGA demo simulation PASS on 2026-05-31, including after
extending TX read decode to `0x40/0x44`.

Fujitsu/VCS two-FPGA package re-run on 2026-06-07 after extending the read mux
to `0x48/0x4c/0x50` for TX timing counters. Single fast case
`+FAST_200M_50M` and 720-run stress `+STRESS_720_13MS` both compile and run;
the default stress phase passes, while an additional `RX_PHASE_NS=0.000`
single-case check exposes an SPI slave oversampling timing corner outside the
register block.

## Open Questions

- None recorded.

## Modification Log

### 2026-05-28

- Added initial register map implementation matching the demo README.

### 2026-05-31

- Replaced root-demo register semantics with TX/RX two-FPGA link maps while
  preserving simple single-cycle read/write behavior.
- Extended TX read mux to expose `stat8/stat9` at `0x40/0x44` for
  `LAST_FAIL_PACKET_ID` and `LAST_RX_STATUS`; RX map remains unchanged.

### 2026-06-07

- Added `stat12` and extended the read mux so TX exposes `stat10/stat11/stat12`
  at `0x48/0x4c/0x50` for `last_test_cycles`, `max_test_cycles`, and
  `over_time_limit_cnt`. RX also decodes the extra slot for map consistency,
  with the current RX top tying it to zero.
