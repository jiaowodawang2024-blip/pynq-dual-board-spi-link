# simple_reg_if

## Current Intent

Minimal memory-mapped register helper. The root demo version supports the
two-FPGA SPI link TX/RX register maps with write-one-pulse control, TX config
registers, and read muxing for status/stat counters.

## Interface

Register bus: `reg_wr_en`, `reg_wr_addr`, `reg_wr_data`, `reg_rd_en`,
`reg_rd_addr`, and `reg_rd_data`. `IS_TX` selects TX config/status map or RX
status-only map. For TX, `FIXED_SPI_CLOCK_DIV` now controls the reported SPI
divider and writes to `0x10` are ignored.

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

### 2026-06-11

- Added TX-only CPU-managed control pulses on `CTRL[7:3]`: build packet, send
  once, accept packet, retry packet, and drop packet.
- Added `CFG2[9]` as `cfg_cpu_managed_enable`; existing retry enable remains
  on `CFG2[8]`.
- Verified with local Icarus via `sim/run_cpu_managed_sim.sh` and the full
  `tb_spi_link_two_fpga.v` regression. Both simulations end in `PASS`.

### 2026-06-14

- Extended the shared read mux to expose diagnostic registers at `0x60`,
  `0x64`, `0x68`, and `0x6c` while preserving the existing low register map.
- TX now uses high readback slots for CPU-managed buffer level, buffer space,
  and last response code. RX uses the new slots for committed FIFO level/space
  plus ACK_COMMIT, BUSY_HOLD, and NACK_DROP software-decision counters.
- Verified with local Icarus focused ARQ simulation:
  `IVERILOG=/home/lucas/tools/iverilog/usr/bin/iverilog VVP=/home/lucas/tools/iverilog/usr/bin/vvp ./sim/run_cpu_managed_sim.sh`
  prints `PASS`.
- Attempted the full local `sim/run_sim.sh` regression; it was manually
  terminated after more than six minutes in the long legacy lifecycle case, so
  it is not recorded as passed for this change.
- The updated register map was included in the regenerated TX and RX Vivado
  bitstreams. TX bitgen completed with WNS 8.188 ns / WHS 0.021 ns; RX bitgen
  completed with WNS 1.278 ns / WHS 0.088 ns. Artifact hashes were refreshed in
  `artifacts/SHA256SUMS` and verified with `sha256sum -c`.

### 2026-06-14

- Added the explicit CPU-managed response-poll control pulse on `CTRL[8]` and
  connected it through the TX/RX tops for stop-and-wait ARQ polling.
- Confirmed the updated map with local Icarus
  `sim/run_cpu_managed_sim.sh`; clean batch delivery, retry after NACK, and
  invalid-response/drop cases pass.

### 2026-06-23

- Added `FIXED_SPI_CLOCK_DIV` and made TX readback at `0x10` return that
  parameter value. TX writes to `0x10` are intentionally ignored so software can
  no longer change SPI frequency at runtime.
- Left non-TX behavior on the stored divider register for compatibility.
- Local Icarus compile of the root and dual RX DMA simulation RTL passed after
  the change.

### 2026-06-24

- Added TX `CFG2[10]` readback as the software-visible FIFO-only timing-variant
  marker. RX readback keeps bit10 clear.
