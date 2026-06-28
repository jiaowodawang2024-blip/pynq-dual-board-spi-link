# tb_spi_link_dual_rx_dma

## Current Intent

Simulation testbench for two independent CPU-managed TX cores feeding one
dual-lane RX DMA core. It validates DDR record contents by capturing the
AXI-Stream output into a behavioral memory and parsing the fixed record format.

## Interface

The testbench instantiates two `spi_link_tx_top` modules and one
`spi_link_rx_dual_top`. It drives the TX register buses with CPU-managed build,
send, poll, and accept operations. It drives RX capture registers on the RX
core clock and routes the RX AXI-Stream output through a simulation-only
async FIFO model before a DMA/DDR capture model.

Plusargs:
- `+PACKETS_PER_LANE=N` changes packet count.
- `+PAYLOAD_LEN=N` changes payload length.
- `+AXIS_BACKPRESSURE` toggles AXI ready periodically.
- `+FULL_720X4` runs 2880 packets per lane, matching 720 rounds * 4 frames.
- `+TX0_PHASE_PS=N`, `+TX1_PHASE_PS=N`, `+RX_PHASE_PS=N`, and
  `+DMA_PHASE_PS=N` set clock start phases in picoseconds.
- `+TX0_HALF_PERIOD_PS=N`, `+TX1_HALF_PERIOD_PS=N`,
  `+RX_HALF_PERIOD_PS=N`, and `+DMA_HALF_PERIOD_PS=N` set independent clock
  half-periods in picoseconds. Defaults keep TX0/TX1/RX at 200 MHz and DMA at
  142.857 MHz.
- `+CDC_STRESS_BUSY` enables a longer DMA-ready stall pattern. The current
  CPU-managed one-packet-at-a-time traffic may still complete without RX BUSY
  polls; this is reported as a note, not a failure.

## Timing and Reset

TX0 and TX1 run on independent 200 MHz clocks. The RX dual core and AXI-Lite
register interface run on a separate 200 MHz clock. The DMA/DDR capture model
runs on a 142.857 MHz clock behind `axis_async_fifo_model`, matching the
achievable PS FCLK1/HP0 setting. Default phases are:
TX0 0 ps, TX1 500 ps, RX core 1000 ps, DMA 1500 ps. Resets are released per
domain with small skew.

TX `FIXED_SPI_CLOCK_DIV=1` at 200 MHz produces the intended 50 MHz SPI SCLK.
TX software poll logic waits for fresh `result_ready` so stale BUSY responses
are not reused.

## Verification Status

Local Icarus PASS on 2026-06-22:
- default 8 packet/lane.
- `+AXIS_BACKPRESSURE`.
- `+PACKETS_PER_LANE=32`.

Fujitsu VCS PASS on 2026-06-22:
- default 8 packet/lane through `make sim DMP_WAV=off`.
- direct `./simv +AXIS_BACKPRESSURE`.
- direct `./simv +PACKETS_PER_LANE=32`.
- direct `./simv +FULL_720X4`, reporting 155520 AXI words.

Local Icarus PASS on 2026-06-23 after mixed-clock CDC bench update:
- `./sim/run_dual_rx_dma_sim.sh`
- `./sim/run_dual_rx_dma_sim.sh +AXIS_BACKPRESSURE`
- `./sim/run_dual_rx_dma_sim.sh +PACKETS_PER_LANE=16 +CDC_STRESS_BUSY`
  transferred 864 source/CDC/DMA words and reported no BUSY polls for the
  current CPU-managed traffic pattern.

Local Icarus phase sweep on 2026-06-23:
- `CASE_TIMEOUT=10s ./sim/run_dual_rx_dma_phase_sweep.sh` reported the first
  failing case at `RX_PHASE_PS=0 TX1_PHASE_PS=0 DMA_PHASE_PS=0`, with lane0
  and lane1 failing to receive ACKs for packet0 and packet1 before timeout.

Local Icarus PASS on 2026-06-24 after RX timing changes:
- default 8 packet/lane, `+AXIS_BACKPRESSURE`, and
  `+PACKETS_PER_LANE=16 +CDC_STRESS_BUSY`.
- nonzero phase points
  `RX/TX1/DMA=1250/625/1750 ps`, `2500/1250/3500 ps`, and
  `4375/1875/5250 ps`.
- all passing runs transferred the exact 432 or 864 source/CDC/DMA words and
  retained a single final TLAST. Busy-stress still reports no observed BUSY
  polls for the current CPU-managed traffic pattern.

## Open Questions

- Add a deterministic short RX lane FIFO-full/BUSY scenario that does not
  rely on DMA-side stalls alone and does not make software polling dominate
  runtime.
- Investigate whether the all-zero TX/RX phase failure is an expected SPI
  sampling-edge collision or a design CDC/phase bug.

## Modification Log

### 2026-06-27

- Added independent clock half-period plusargs so TX0, TX1, RX core, and DMA
  clocks can be simulated with separate nominal frequencies instead of only
  fixed phase offsets.
- Confirmed the RX PYNQ BD clocking model used by the TB: RX core and RX
  AXI-Stream source run from FCLK0 at 200 MHz, AXI DMA/HP0 run from FCLK1 at
  142.857 MHz, and an AXIS clock converter bridges the two domains.
- Local Icarus passed the default run after the clock-plusarg change and passed
  `+PACKETS_PER_LANE=16 +AXIS_BACKPRESSURE +CDC_STRESS_BUSY` with slight
  independent TX/RX clock drift
  (`TX0_HALF_PERIOD_PS=2501`, `TX1_HALF_PERIOD_PS=2499`,
  `RX_HALF_PERIOD_PS=2500`, `DMA_HALF_PERIOD_PS=3500`).

### 2026-06-22

- Added dual-lane RX DMA functional testbench with record parsing and payload
  verification.
- Added Icarus runner and mk_sim/VCS project integration.

### 2026-06-23

- Changed the testbench from a single shared clock to independent TX0/TX1
  200 MHz clocks, RX-core 200 MHz clock, and DMA-side 150 MHz clock with
  phase plusargs.
- Added `axis_async_fifo_model` as a simulation-only AXI-Stream CDC bridge
  between the RX core and DMA/DDR capture model.
- Added AXI-Stream source and DMA-side protocol checks for stable stalled
  payloads, `TKEEP == 4'hF`, no X/Z payloads, exact word counts, and single
  final-word TLAST.
- Added `run_dual_rx_dma_phase_sweep.sh` with per-case timeout reporting.
- Synced the updated testbench and FIFO model into the mk_sim VCS project and
  updated `sim_spi_link_dual_rx_dma.f`.
