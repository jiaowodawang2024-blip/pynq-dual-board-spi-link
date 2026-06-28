# tb_spi_link_two_fpga

## Current Intent

Full dual-board SPI link regression testbench. It connects `spi_link_tx_top`
and `spi_link_rx_top` through SPI wires, injects link faults, and checks packet,
retry, timeout, ACK timing, and CPU-managed compatibility behavior.

The testbench is verification-only and must not be synthesized.

## Interface

No external ports. The testbench instantiates TX and RX cores, drives register
write/read tasks, controls SPI fault injection, and checks status/stat counters.

## Timing and Reset

The testbench generates local clocks and active-low reset. SPI transfers are
exercised at bit level through the TX master and RX slave PHY instances, so
long frame-count cases can take substantial simulator time.

## Verification Status

The run entrypoint is `sim/run_sim.sh`, which now syncs canonical RTL/testbench
sources into the mk_sim project at `mk_sim/spi_link_two_fpga`, runs `make find`,
and invokes the requested mk_sim target instead of compiling directly with
Icarus.

Use `SIM_TARGET=com_view ./sim/run_sim.sh` for a mk_sim compile/elaborate pass,
or `./sim/run_sim.sh` for `make sim`. These require the Fujitsu/VCS tool
environment unless an equivalent VCS setup is available locally.

Wave dumping is disabled by default. In mk_sim/VCS, use `DMP_WAV=on` for FSDB.
In non-mk_sim flows that do not define `FSDB_KNOB`, use `+DUMP_VCD` to request
VCD output explicitly.

## Open Questions

- Full mk_sim/VCS pass status for the current subproject entrypoint still needs
  to be recorded after running on Fujitsu.

## Modification Log

### 2026-06-14

- Added an in-subproject mk_sim wrapper project for this full dual-board
  regression and changed `sim/run_sim.sh` to sync sources, run `make find`, and
  invoke `make sim` there.
- Source RTL and testbench files remain canonical in `rtl/` and `sim/`; the run
  script refreshes mk_sim-local copies before compiling.
- Disabled unconditional VCD dumping so mk_sim/VCS runs do not generate large
  waveform files unless explicitly requested.
- Fujitsu/VCS `SIM_TARGET=com_view ./sim/run_sim.sh` compiled, elaborated, and
  ran through the full mk_sim entrypoint. The legacy 360-frame timing section
  completed with 360 ACKs and no NACK/timeout/fail counts, but the CPU-managed
  compatibility section timed out with TX status `0x00009001`; final result was
  `FAIL error_count=37`. This is not recorded as a passing regression.
