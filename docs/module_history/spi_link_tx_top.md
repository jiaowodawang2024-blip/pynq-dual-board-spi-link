# spi_link_tx_top

## Current Intent

FPGA-A top for the two-FPGA SPI link demo. It configures and runs an automated
packet test, sends deterministic packets as SPI master, handles ACK/NACK or
timeout, and exposes TX counters on a simplified register bus.

## Interface

Inputs: `clk`, active-low `rst_n`, simple register bus, and `spi_miso`.
Outputs: register read data plus SPI master pins `spi_cs_n`, `spi_sclk`,
`spi_mosi`. `debug_status` mirrors the live TX status bits for board wrappers.

## Timing and Reset

All control logic is synchronous to `clk`. `sw_reset` resets TX core state while
keeping the register block alive. SPI is mode 0 with CS held low for a complete
packet plus ACK phase. `FIXED_SPI_CLOCK_DIV` fixes the SPI master divider at
synthesis time; software register writes no longer change SCLK frequency.

## Verification Status

Icarus Verilog compile and simulation PASS on 2026-05-31 through
`tb/tb_spi_link_two_fpga.v`. Re-run on 2026-05-31 after adding TX link-quality
debug registers; simulation still prints `PASS`.

Re-run on 2026-05-31 after adding ACK turnaround gap; simulation still prints
`PASS`.

Re-run on 2026-06-04 after changing ACK/NACK handling to MISO sequence
detection; `tb/tb_spi_link_two_fpga.v` still prints `PASS`.

Re-run on 2026-06-07 with ACK/MISO delay diagnostics added to
`tb/tb_spi_link_two_fpga.v`; Icarus simulation prints `PASS`. The diagnostic
scan shows RX generated `8'h79` in all cases, TX captured ACK with 0 clk MISO
delay, and TX missed ACK when the MISO path was delayed by 1/2/4/8 core clocks.

Re-run on 2026-06-07 after gating ACK dummy issue to one accepted byte per
attempt; Icarus simulation prints `PASS`. Delay diagnostics still show shifted
first-byte results under synthetic MISO delay, but no later all-zero dummy byte
overwrites the first ACK response.

Re-run on 2026-06-07 after adding the script-equivalent 360-frame retry timing
case from `pynq/tx_retry_360_timing.py`. Initial exact-parameter simulation
failed with `LAST_RX_STATUS=0x00000500` because the ACK turnaround gap was
counted from packet-builder completion instead of actual SPI completion. After
gating the turnaround counter with `phy_tx_ready_w`, the full regression prints
`PASS`; the 360-frame case reports 360 TX ACKs, 0 timeouts, and
`LAST_RX_STATUS=0x00000179`.

Fujitsu/VCS sim package `spi_link_two_fpga/` created on 2026-06-07 and run on
the Fujitsu server with `make sim DMP_WAV=on DMP_WAV_BGN=0`. Result: `PASS`;
FSDB generated at `spi_link_two_fpga/sim/spi_link_two_fpga/simul_data/wave_form.fsdb`.

Re-run on 2026-06-07 after adding TX-side 360-test timing counters and
asynchronous 200 MHz TX/RX core clock stress scenarios. Fujitsu/VCS single-case
`make sim DMP_WAV=off SIM_ARGS=+FAST_200M_50M` reports `PASS` with
`last_cycles=322201`. Fujitsu/VCS 720-run stress
`make sim DMP_WAV=off SIM_ARGS=+STRESS_720_13MS` reports `PASS` with
`fail_count=0`, `functional_fail_count=0`, `over_13ms_count=0`, and
`max_observed_ms=1.611005` at the default `RX_PHASE_NS=0.625`.

Additional phase checks on 2026-06-07 show an RX SCLK oversampling corner:
`RX_PHASE_NS=0.000` fails the fast 360-frame case with all TX attempts timing
out (`tx_att=1440`, `tx_timeout=1440`, `last_rx=0x0000050f`), while
`RX_PHASE_NS=1.250` passes with `last_cycles=322201`. The failure is consistent
with the RX slave's two-flop synchronized SCLK edge detection being too late
for 50 MHz SPI when a 200 MHz RX core clock edge is aligned to the SCLK edge;
the MISO shift can occur at the same time the TX master samples the next bit.

Added a TX-only reset reproduction on 2026-06-07. Local Icarus
`+FAST_200M_50M +TX_ONLY_RESET_REPRO` shows the first dual-reset 360-frame run
passes, the second TX-only-reset run reproduces the PYNQ failure signature
(`tx_att=1440`, `tx_ack=0`, `tx_nack=1440`, `tx_retry=1080`, `tx_fail=360`,
`last_rx=0x0000011f`, `cycles=1287721`), and a final dual-reset run recovers.
This confirms TX can restart from `ST_IDLE`, but a matching RX reset/clear is
required when each run restarts packet IDs from 0.

After adding RX fixed run-boundary auto reset on 2026-06-07, local Icarus and
Fujitsu/VCS `+FAST_200M_50M +TX_ONLY_RESET_REPRO` pass with the second run
resetting only TX (`tx_att=360`, `tx_ack=360`, `tx_nack=0`, `last_rx=0x00000179`).
Fujitsu/VCS `+STRESS_TX_ONLY_RESET` passes 720 TX-only-reset runs with
`fail_count=0`, `functional_fail_count=0`, and `over_13ms_count=0`.

Local Icarus dual-lane RX DMA regression PASS on 2026-07-02 after restoring
the TX PYNQ wrapper to CPU-managed `spi_link_tx_top`: default, drift/stress,
and full `+FULL_720X4` runs all completed with 50 MHz SCLK checks and no
functional errors. A Vivado 2020.1 200 MHz TX PYNQ implementation rebuilt the
CPU-managed module-reference DCP but missed setup timing after route
(`WNS=-0.864 ns`, `TNS=-57.089 ns`, 228 failing endpoints). The worst path is
inside `spi_link_tx_top`, from `build_wr_ptr_q_reg[6]` through pointer and
packet-ready compare logic to `packet_done_is_last_q_reg`; no board artifact
was exported from this failed timing run.

Re-run on 2026-07-02 after equivalent RTL timing cleanup for the CPU-managed
TX path. Local dual-RX DMA simulations passed for default, drift/backpressure
stress, and full `+FULL_720X4` cases. The focused CPU-managed script could not
run in this environment because `vcs` is not installed. Vivado 2020.1 rebuilt
the CPU-managed module-reference DCP and the guarded TX PYNQ 200 MHz
implementation passed routed timing with setup slack `0.011 ns`, hold slack
`0.051 ns`, and setup `TNS=0.000 ns`. The exported HWH reports
`PCW_FPGA0_PERIPHERAL_FREQMHZ=200.0` and `S_AXI_ACLK=200000000`.

## Open Questions

- The legacy two-FPGA functional testbench still assumes runtime
  `spi_clock_div=200` in several ACK timing checks and needs to be retuned for
  fixed-divider operation before it can be used as a pass/fail regression.

## Modification Log

### 2026-07-02

- Reworked CPU-managed timing-only decode without changing external registers,
  packet format, software handshakes, SPI frequency, or RX behavior. Result
  entry now uses explicit auto/CPU result-entry events, and packet-last status
  is precomputed instead of deriving from live packet counters on the result
  path.
- Added internal predecode/state registers for CPU payload last index, CPU
  build active, timeout countdown, packets-left/current-last, automatic ACK
  gap active, and ACK sample enable. These remove high-fanout FSM and live
  compare cones from routed 200 MHz paths.
- CPU send path now advances the packet RAM read address from a registered
  address and uses the predecoded last payload index.
- Verification on final RTL: `./sim/run_dual_rx_dma_sim.sh` PASS
  (`source_words=432`, `sclk_checks=5768/5768`); drift/backpressure stress
  PASS (`source_words=864`, `sclk_checks=11536/11536`); `+FULL_720X4` PASS
  (`source_words=155520`, `sclk_checks=2076480/2076480`).
- `./sim/run_cpu_managed_sim.sh` was attempted but did not run locally because
  `vcs` is not installed.
- Vivado 2020.1 guarded TX PYNQ 200 MHz build passed and exported
  `E:/Xilinx_old/pynq/spi_link_tx_pynq.bit` and `.hwh`, plus matching copies
  under `E:/Xilinx_old/artifacts/tx`. SHA-256:
  bit `de9d29cffa46181af84d67a4258d905e892be0605c0fa522d2add154f5870bd3`,
  hwh `67a944b2b7b0ed97e6f5f971a85dd913429724568a80fab1b39d02978a31988d`.

### 2026-06-17

- Added CPU-managed response-poll turnaround after poll byte1 (`0xA7`) before
  the dummy response byte. The master keeps CS low and SCLK low while waiting,
  and the existing poll timeout continues to cover the full poll transaction.
- Gated CPU poll response capture to the delayed dummy byte window so byte0/1
  receive completions cannot be mistaken for the response byte.
- Added an internal minimum divider for the CPU poll response byte only
  (`CPU_POLL_RESPONSE_MIN_DIV=6`) to provide MISO sample margin for asynchronous
  same-frequency TX/RX clocks and up to three TX-clock return-path delay cycles.
  Packet sends and the two poll command bytes still use the configured SPI
  divider; no AXI register or PYNQ API changed.
- Verified locally with focused Icarus CPU-managed ARQ simulation: 100 MHz
  phase sweep at `RX_PHASE_PS=0,1250,2500,3750,5000,6250,7500,8750` with
  `SPI_DIV=1`; 200 MHz phase sweep at
  `RX_PHASE_PS=0,625,1250,1875,2500,3125,3750,4375` with `SPI_DIV=1`; and
  `SPI_DIV=2` with `MISO_DELAY=0,1,2,3`. All runs printed `PASS`.
- Synced to Fujitsu and ran the focused VCS regression with
  `SIM_ARGS="+CORE_100M +RX_PHASE_PS=0 +SPI_DIV=1" DMP_WAV=off`; VCS printed
  `PASS` and results were pulled back.

### 2026-06-23

- Added the `FIXED_SPI_CLOCK_DIV` parameter and connected it directly to the
  SPI master PHY. The CPU poll response byte no longer applies a separate
  runtime minimum divider, removing the timing-critical dynamic divider mux
  from the TX SPI path.
- Wired `simple_reg_if` with the same fixed divider so TX software readback
  reports the synthesized value while runtime writes to the divider register
  are ignored.
- Synced the current TX RTL into the local dual RX DMA and two-FPGA simulation
  source snapshots. Local Icarus compile of the root and dual RX DMA simulation
  RTL passed. The legacy root functional run still fails ACK expectations
  because the testbench continues to model the old runtime slow divider
  settings.
- Ran a fresh local Windows Vivado 2020.1 TX PYNQ implementation at FCLK0
  200 MHz with the BD pin ILA removed and the optional ACK ILA resolved by the
  empty stub. The build reached routed bitgen, but timing failed
  (`WNS=-0.538 ns`, `TNS=-24.610 ns`, 163 setup failing endpoints), so the
  generated bitstream was not copied to `E:/Xilinx/pynq` or repository
  artifacts.

### 2026-06-11

- Added CPU-managed BRAM packet mode alongside the existing automatic test
  mode. In CPU-managed mode, `tx_packet_builder` writes one packet into an
  internal 512-byte buffer, the SPI master sends that buffered packet once, and
  the RTL only reports ACK/NACK/timeout result status.
- Added software control handshake support for build, send-once, accept,
  retry, and drop decisions. Retry reuses the buffered packet and does not
  advance `current_packet_id`; accept/drop releases the buffer and advances to
  the next packet ID.
- Extended `STATUS` with packet-ready, result-ready, ACK, NACK, timeout,
  build-busy, send-busy, and CPU-managed mode bits while preserving the
  original low busy/done/error/waiting-ACK bits.
- Verified with `sim/run_cpu_managed_sim.sh` using the local Icarus toolchain:
  clean ACK/accept, NACK then software retry of the same packet, and
  timeout/drop all pass.
- Re-ran the full `tb_spi_link_two_fpga.v` regression with local Icarus. The
  complete log ends in `PASS`, including the existing 360-frame automatic
  retry timing case and the new CPU-managed BRAM cases.

### 2026-06-11

- Added a synthesis-only TX ILA instance covering the external SPI pins and
  internal ACK receive path, including state, ACK shift/detect signals,
  packet ID, timeout count, and last receive status.
- The Vivado build replaces the older BD pin-only ILA with this unified
  22-probe, 32768-sample capture core.
- Verified the full local RTL regression, including the 360-frame test with
  360 ACKs and no timeout.
- Generated the routed TX bitstream and matching LTX with Vivado 2020.1.
  Timing passed with WNS 7.906 ns and WHS 0.037 ns; routed DRC had no errors.
- Regenerated the TX bitstream after the run-reset and ACK-turnaround fixes
  using `E:/Xilinx/scripts/add_tx_ack_ila_build.tcl`, which rebuilds the
  module-reference OOC DCP with `ila_tx_ack_stub.v`, stitches the real
  `ila_tx_ack` DCP into the synthesized top design, and writes matching bit/LTX
  outputs. Vivado 2020.1 completed bitgen with 0 errors; routed timing met
  constraints with WNS 8.188 ns and WHS 0.021 ns. Routed DRC had only the
  expected debug-hub/ILA `RTSTAT-10` no-routable-loads warning.
- Updated `artifacts/tx/spi_link_tx_pynq.bit`, `.ltx`, and `.hwh`; copied the
  matching bit/LTX to `E:/Xilinx/pynq`; and added the TX ACK ILA build script
  plus synthesis stub to the repository for reproducible bitstream generation.

### 2026-05-31

- Added automated TX test FSM, retry/no-retry behavior, timeout handling, and
  TX statistic register map for the two-FPGA SPI link demo.
- Added `LAST_FAIL_PACKET_ID` and `LAST_RX_STATUS` readback for packet-level
  link-quality reporting from PYNQ.
- Added a 64-cycle ACK turnaround gap between the final packet byte and the
  ACK dummy byte so a real RX FPGA has time to load ACK/NACK onto MISO.

### 2026-06-04

- Changed ACK/NACK recognition from byte-completion-only `phy_rx_data` checks
  to ACK-window MISO sequence detection for `8'h79` and `8'h1F`.
- Gated invalid ACK-byte handling so the final packet byte's `rx_valid` cannot
  be mistaken for an ACK dummy response.
- After detecting ACK/NACK, TX deasserts the ACK dummy request and waits for
  the active SPI byte to finish before entering result handling.

### 2026-06-07

- Added testbench-only ACK diagnostics for MISO delay tolerance. No TX RTL
  behavior changed.
- Added `ack_dummy_sent_q` gating so the ACK phase can only present one dummy
  byte to `spi_master_phy` per attempt, preventing a missed first ACK byte from
  being overwritten by a second dummy byte response.
- Added a script-equivalent 360-frame retry timing simulation and fixed ACK
  turnaround timing so the post-packet gap starts only after `spi_master_phy`
  returns ready from the final packet byte.
- Added a Fujitsu/VCS simulation package for Verdi waveform review of the
  two-FPGA ACK/Retry case.
- Added internal 360-test elapsed-cycle accounting: `last_test_cycles`,
  `max_test_cycles`, and `over_time_limit_cnt` are exposed through the TX
  register map. The fixed over-limit threshold is 2,600,000 TX core cycles
  (13 ms at 200 MHz).
- Extended the Fujitsu/VCS two-FPGA testbench with asynchronous TX/RX core
  clocks, 200 MHz core / 50 MHz SPI operation, a single fast 360-frame case,
  and a 720-iteration 360-frame stress case with a 13 ms per-run assertion.
- Recorded a remaining corner in the asynchronous-clock SPI slave path:
  `RX_PHASE_NS=0.000` fails at 50 MHz SPI because two-flop SCLK synchronization
  can delay the slave's MISO shift until the TX sample edge.
- Added `+TX_ONLY_RESET_REPRO` to prove the PYNQ notebook failure mode when TX
  is reset between runs but RX sequence state is not cleared.
- Verified TX-only reset operation after RX auto-boundary reset was added; TX
  RTL behavior did not change.
- Extended the Fujitsu/VCS fault-injection testbench with packet-ID/attempt
  targeted MOSI corruption, one-shot ACK loss, and partial-run packet-0
  resynchronization cases. TX RTL behavior did not change.
- Fujitsu/VCS `+RX_RETRY_RESYNC`, TX-only reset recovery, and the default
  regression all pass with the RX idempotent ACK/resynchronization change.

### 2026-06-14

- Updated CPU-managed software/testbench flow to distinguish packet-send
  completion from response-poll completion. `send_once` and `retry_packet` now
  wait for `packet_sent`; `poll_response` drives the explicit response-poll
  command and waits for `result_ready`.
- Updated status decoding in the PYNQ helper for `packet_sent`,
  `busy_response`, `invalid_response`, and `poll_busy` so software retry/drop
  decisions match the RTL status map.
- Verified the focused CPU-managed ARQ flow locally with
  `sim/run_cpu_managed_sim.sh`; clean ACK/accept, NACK then software retry, and
  invalid-response/drop pass.
- Increased the CPU-managed TX staging memory to 4096 bytes and exposed
  CPU-managed buffer level, free space, and last response code through readback
  registers. The protocol payload limit remains 1024 bytes per packet to match
  the RX candidate buffer.
- Extended the focused ARQ simulation to fill the RX 4096-byte committed FIFO,
  verify TX/RX FIFO-space readbacks, and confirm a no-space RX commit returns
  BUSY until software drops the pending packet.
- Verified with local Icarus focused ARQ simulation:
  `IVERILOG=/home/lucas/tools/iverilog/usr/bin/iverilog VVP=/home/lucas/tools/iverilog/usr/bin/vvp ./sim/run_cpu_managed_sim.sh`
  prints `PASS`.
- Attempted the full local `sim/run_sim.sh` regression; it was manually
  terminated after more than six minutes in the long legacy lifecycle case, so
  it is not recorded as passed for this change.
- Changed the optional internal `ila_tx_ack` instantiation guard from
  `SYNTHESIS` to explicit `TX_ACK_ILA`. The PYNQ TX module-reference OOC run
  does not include the standalone `ila_tx_ack_stub.v`, so enabling this ILA by
  default blocks bitstream generation. Wrapper/BD-level ILA remains available
  for board debug.
