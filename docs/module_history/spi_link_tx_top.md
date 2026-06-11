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
packet plus ACK phase.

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

## Open Questions

- None recorded.

## Modification Log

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
