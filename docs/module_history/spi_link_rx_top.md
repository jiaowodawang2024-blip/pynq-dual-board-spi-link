# spi_link_rx_top

## Current Intent

FPGA-B top for the two-FPGA SPI link demo. It receives SPI packets as a slave,
checks packet structure, sequence, payload pattern, and CRC, returns ACK/NACK,
and exposes RX counters through a simplified register bus.

## Interface

Inputs: `clk`, active-low `rst_n`, simple register bus, and SPI slave pins
`spi_cs_n`, `spi_sclk`, `spi_mosi`. Output: `spi_miso`, register read data,
and debug-only RX byte/ACK event signals for board ILA bring-up.

## Timing and Reset

SPI slave samples mode-0 SCLK into the `clk` domain. ACK/NACK is loaded after
CRC receipt and shifted during the next master dummy byte.

## Verification Status

Icarus Verilog compile and simulation PASS on 2026-05-31 through
`tb/tb_spi_link_two_fpga.v`. Recompiled after adding debug outputs.

Icarus simulation PASS on 2026-06-07 after adding testbench ACK diagnostics.
The RX side generated one `8'h79` ACK in each 0/1/2/4/8 clk MISO-delay
diagnostic case.

Icarus simulation PASS on 2026-06-07 with the script-equivalent 360-frame retry
timing case. RX received 360 packets and generated 360 ACKs with no NACKs after
the TX ACK turnaround timing fix.

Icarus `+FAST_200M_50M +TX_ONLY_RESET_REPRO` on 2026-06-07 reproduces the
PYNQ stress failure when TX is reset for a second 360-frame run but RX is not
reset or cleared. After a clean run, RX expects packet ID 360; the next TX run
restarts at packet ID 0, so RX reports 1440 sequence-error NACKs across
360 packets with three retries each. A following dual reset recovers cleanly.

Added fixed run-boundary auto reset on 2026-06-07. `AUTO_RUN_RESET_EN` defaults
on and `RUN_PACKET_NUM` defaults to 360. RX counts successful ACK packets and,
at the boundary, clears only run-state so the next packet 0 is accepted while
statistics remain cumulative. Local Icarus
`+FAST_200M_50M +TX_ONLY_RESET_REPRO` passes with the second TX-only-reset run
showing 360 TX ACKs and cumulative RX ACK count 720. Icarus with
`RX_AUTO_RESET_OFF` still reproduces the old NACK failure. Fujitsu/VCS
`+FAST_200M_50M +TX_ONLY_RESET_REPRO` passes, and VCS
`+STRESS_TX_ONLY_RESET` passes 720 TX-only-reset runs with fail_count=0.

Vivado RX bitstream rebuilt on 2026-06-07 using the RX build Tcl. Synthesis
log shows
`AUTO_RUN_RESET_EN=1` and `RUN_PACKET_NUM=360`; `impl_1` reached
`write_bitstream Complete!`. Routed timing met constraints with WNS 1.426 ns,
TNS 0.000, WHS 0.056 ns. The generated `fpga_rx_board_top.bit` had md5
`a3625d9ab541072c3616b2aa92cab3c7`.

PC-B RX PYNQ overlay implementation on 2026-06-16 generated bit/HWH artifacts
after the missing BD/IP instantiation was added, but routed timing did not
close at 100 MHz. The analysis points to the CPU-managed candidate buffer and
committed RX FIFO being inferred as large FF/LUT register arrays; WNS was
`-0.616 ns` with routing-dominated paths into `rx_fifo_data_q`. See
`docs/analysis/rx_timing_violation_analysis.md`.

## Open Questions

- Refactor `candidate_mem_q`, `rx_fifo_data_q`, and `rx_fifo_last_q` into
  BRAM/FIFO-style structures before rebuilding the RX PYNQ overlay for lab use.

## Modification Log

### 2026-06-16

- Synced PC-B RX PYNQ overlay scripts/artifacts back to WSL. No RX RTL source
  changed during the sync.
- Recorded the current RX PYNQ timing failure: the deep CPU-managed FIFO and
  staging memories need structural RTL work, likely `xpm_fifo_sync` or an
  explicit BRAM-backed circular FIFO with `{last, data}` packing.

### 2026-05-31

- Added RX top integration with slave PHY, parser, pattern/CRC checks, ACK
  generator, sequence tracking, and statistics.
- Added debug outputs for `rx_valid`, `rx_data`, `packet_done`, `ack_valid`,
  and `ack_data` so board-level ILA can inspect RX progress without changing
  RX packet behavior.

### 2026-06-07

- Used existing debug outputs in the two-FPGA testbench to prove ACK generation
  separately from TX ACK capture. No RX RTL behavior changed.
- Verified RX packet/ACK behavior under the 360-frame retry timing test derived
  from `pynq/tx_retry_360_timing.py`. No RX RTL behavior changed.
- Added a TX-only reset reproduction test. No RX RTL behavior changed; the test
  documents that RX `expected_packet_id` is run state and must be cleared when
  TX restarts packet IDs from 0.
- Added parameterized RX auto-boundary reset for fixed-size runs. The default
  boundary is 360 successful ACK packets; reaching it clears run-state but not
  RX statistic counters.
- Rebuilt the RX Vivado bitstream and updated the PYNQ timing notebook/helper
  so no-RX-reset runs stay aligned to the fixed 360-packet RX boundary.
- Added idempotent duplicate-packet handling. A fully valid repeat of the most
  recently ACKed packet is ACKed again without advancing the expected packet
  ID or the unique-packet run count, allowing TX retry after a lost ACK.
- Added packet-0 run resynchronization. When RX is partway through a run and
  receives packet 0, sequence mismatch is suppressed for that candidate; RX
  commits the new run only after header, payload, and CRC checks pass.
- Kept ordinary NACK behavior unchanged: invalid expected, duplicate, or
  packet-0 candidates do not advance or reset sequence state.
- Fujitsu/VCS `+RX_RETRY_RESYNC` passes targeted packet-141 data corruption,
  packet-141 ACK loss, and partial-run packet-0 corruption/retry cases.
- Fujitsu/VCS `+FAST_200M_50M +TX_ONLY_RESET_REPRO` passes with the second
  TX-only-reset run completing 360 attempts, 360 ACKs, no retry, and no fail.
- The default Fujitsu/VCS regression passes, including the existing ACK delay,
  NACK retry, timeout, and script-equivalent 360-frame tests.
- Rebuilt the RX Vivado bitstream after adding idempotent duplicate ACK and
  packet-0 resynchronization. Vivado 2020.1 synthesis and implementation
  completed through `write_bitstream` with 0 DRC errors. Routed timing met all
  constraints with WNS 1.216 ns, TNS 0.000 ns, and WHS 0.043 ns. The generated
  `fpga_rx_board_top.bit` had md5 `3e03a2177b5c2a26bff58d69bc7cbcca`; the matching
  `fpga_rx_board_top.ltx` was also regenerated.
- Regenerated the RX Vivado bitstream after replacing implicit 360-packet
  boundary recovery with explicit run-start/abort/reset lifecycle handling.
  Vivado 2020.1 `rebuild_rx_bitstream.tcl` completed synthesis and
  implementation through `write_bitstream` with 0 errors. Routed timing met
  constraints with WNS 1.278 ns, TNS 0.000 ns, WHS 0.088 ns, and THS 0.000 ns.
  Routed DRC reported only expected debug/standalone-board warnings:
  `RTSTAT-10` for debug nets and `ZPS7-1` because the RX debug project does not
  instantiate PS7.
- Updated `artifacts/rx/fpga_rx_board_top.bit` and `.ltx`, and copied the RX
  existing-project rebuild Tcl into `vivado/scripts/rebuild_rx_bitstream.tcl`.

### 2026-06-14

- Continued CPU-managed ARQ integration by using an explicit TX response-poll
  transfer instead of treating packet send completion as the final ACK/NACK
  result.
- Added a registered RX payload output stage between the committed payload FIFO
  and downstream `rx_payload_*` interface so output data remains stable across
  ready/valid handshakes while the FIFO read pointer advances.
- Verified locally with
  `IVERILOG=/home/lucas/tools/iverilog/usr/bin/iverilog VVP=/home/lucas/tools/iverilog/usr/bin/vvp ./sim/run_cpu_managed_sim.sh`;
  clean 720-byte batch delivery, NACK/software retry, and invalid-response/drop
  cases pass.
- Added CPU-managed diagnostic readbacks for RX committed FIFO level/space and
  software decision counters. `stat18` counts successful ACK_COMMIT commands;
  `stat19` packs BUSY_HOLD and NACK_DROP counters.
- Kept legacy sequence/run tracking active only for non-CPU-managed operation.
  CPU-managed mode continues to rely on software ACK/NACK/BUSY decisions after
  header/length/CRC candidate validation.
- Updated the PYNQ RX AXI-Lite wrapper so committed payload is no longer tied
  off with `rx_payload_ready=1'b1`; software can read payload status at `0x80`
  and read/pop bytes at `0x84`.
- Extended the focused ARQ simulation to cover 4KB RX FIFO backpressure and
  no-space BUSY response handling. The local Icarus focused run prints `PASS`.
- Attempted the full local `sim/run_sim.sh` regression; it was manually
  terminated after more than six minutes in the long legacy lifecycle case, so
  it is not recorded as passed for this change.
