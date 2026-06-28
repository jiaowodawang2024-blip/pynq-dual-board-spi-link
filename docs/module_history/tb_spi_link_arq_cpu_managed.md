# tb_spi_link_arq_cpu_managed

## Current Intent

Focused CPU-managed ARQ simulation for the dual-board SPI link. It connects
`spi_link_tx_top` and `spi_link_rx_top` through SPI wires and exercises
software-visible build/send/poll/accept/retry/drop decisions.

The testbench is verification-only. It must not be synthesized and should keep
waveform hooks simulator-gated so the local Icarus flow remains usable.

## Interface

No external ports. The testbench instantiates TX and RX cores, drives simple
register writes/reads, supplies TX payload bytes, consumes RX payload bytes,
and optionally gates MISO to model an invalid response.

## Timing and Reset

The clock is generated locally. Reset is active-low and held for the initial
setup window. TX payload bytes are advanced from the testbench when
`tx_payload_ready` is observed. RX payload data is checked on
`rx_payload_valid && rx_payload_ready`.

FSDB dumping is enabled only when `FSDB_KNOB` is defined and equal to `"on"`.
The mk_sim VCS makefile defines `FSDB_KNOB` and `FSDB_TIME_BGN` from
`DMP_WAV` and `DMP_WAV_BGN`; the default run keeps `DMP_WAV=off` to avoid
unnecessary waveform I/O.

## Verification Status

Local focused Icarus flow:
`IVERILOG=/home/lucas/tools/iverilog/usr/bin/iverilog VVP=/home/lucas/tools/iverilog/usr/bin/vvp ./sim/run_cpu_managed_sim.sh`
prints `PASS` on 2026-06-14.

The current `sim/run_cpu_managed_sim.sh` entrypoint now syncs canonical sources
into the in-subproject mk_sim project at `mk_sim/spi_link_cpu_managed_arq`, runs
`make find`, and invokes the requested mk_sim target. Use
`SIM_TARGET=com_view ./sim/run_cpu_managed_sim.sh` for a mk_sim
compile/elaborate pass, or `./sim/run_cpu_managed_sim.sh` for `make sim`.

Fujitsu mk_sim/VCS project `spi_link_cpu_managed_arq` compiles and links the
focused testbench after excluding the template empty testbench, template RAM
libraries, and board-level Vivado wrapper. Current VCS run reaches simulation
but fails payload comparison with an apparent testbench/source timing
alignment difference; this is still under debug.

## Open Questions

- Resolve the VCS-only RX payload offset before using the focused VCS run as a
  pass/fail regression.

## Modification Log

### 2026-06-17

- Reworked the focused CPU-managed ARQ testbench to drive TX RTL and TX
  software tasks from `tx_clk`, and RX RTL and RX software tasks from
  independently phased `rx_clk`.
- Added plusargs: `+CORE_100M`, `+CORE_200M`, `+RX_PHASE_PS=<n>`,
  `+SPI_DIV=<n>`, and `+MISO_DELAY=<0..3>`.
- Added concurrent TX/RX software-agent scenarios for immediate ACK_COMMIT,
  delayed ACK_COMMIT with BUSY-before-ACK polling, NACK_DROP then retry/ACK,
  invalid/drop, and a 2-round x 8-frame x 90-byte candidate-only stress run.
- Added a poll-gap assertion tied to the delayed response dummy byte window.
- Verified locally with Icarus using the mk_sim-synced sources. The 100 MHz
  eight-phase sweep, 200 MHz eight-phase sweep, and `SPI_DIV=2`
  `MISO_DELAY=0..3` sweep all printed `PASS`.
- Synced to Fujitsu and ran the focused VCS default case with
  `SIM_ARGS="+CORE_100M +RX_PHASE_PS=0 +SPI_DIV=1" DMP_WAV=off`; it printed
  `PASS`, then generated results were pulled back.

### 2026-06-14

- Added an in-subproject mk_sim wrapper project for the focused CPU-managed ARQ
  regression and changed `sim/run_cpu_managed_sim.sh` to sync sources, run
  `make find`, and invoke `make sim` there instead of compiling directly with
  Icarus.
- Kept source RTL and testbench files canonical in `rtl/` and `sim/`; the run
  script refreshes mk_sim-local copies before compiling.
- Fujitsu/VCS `SIM_TARGET=com_view ./sim/run_cpu_managed_sim.sh` enters the new
  mk_sim project and compiles/elaborates, then reaches the previously recorded
  VCS-only payload-offset failure during the template's `-R` execution. This is
  not recorded as a passing regression.
- Fujitsu/Verdi `SIM_TARGET=chk_view ./sim/run_cpu_managed_sim.sh` starts the
  mk_sim filelist expansion and launches Verdi `-sx -nogui`, but exits with
  `make: *** [chk_view] Error 1` before producing `compiler.log`; this is also
  not recorded as a passing compile check.

### 2026-06-14

- Added an `FSDB_KNOB`-guarded `$fsdbDumpfile/$fsdbDumpvars` block to the
  focused ARQ testbench so the mk_sim/VCS flow writes
  `simul_data/wave_form.fsdb` when `DMP_WAV=on`.
- Kept the FSDB calls behind preprocessor guards so the local Icarus focused
  simulation does not need Verdi PLI support.
