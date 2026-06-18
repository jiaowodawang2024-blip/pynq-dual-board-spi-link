# pynq_spi_link_rx_top

## Current Intent

PYNQ AXI-Lite wrapper for the CPU-managed RX side of the dual-board SPI ARQ
link. It maps AXI-Lite reads/writes onto `spi_link_rx_top` registers and
provides a small AXI-Lite read/pop path for committed payload bytes.

## Interface

Inputs are AXI-Lite clock/reset and slave channels plus external SPI slave pins
`spi_cs_n`, `spi_sclk`, and `spi_mosi`. Outputs are AXI-Lite responses,
`spi_miso`, and LED/debug status signals.

Core RX registers are accessed at their native offsets. Wrapper-local payload
registers are `0x80` for valid/last status and `0x84` for read/pop data.

## Timing and Reset

All wrapper logic is synchronous to `S_AXI_ACLK` with active-low
`S_AXI_ARESETN`. AXI-Lite reads have the same registered read-capture latency
as the TX wrapper. The payload read path holds one byte and backpressures the
core output FIFO until software reads `0x84`.

## Verification Status

The wrapper is syntax-covered by local RTL compile through the focused
CPU-managed ARQ simulation. The payload read/pop MMIO path has not yet been
exercised by an AXI-Lite wrapper testbench.

PC-B generated an RX PYNQ overlay project on 2026-06-16 with PS7, AXI
interconnect, the `pynq_spi_link_rx_top` module reference, exported SPI/LED
ports, and fixed AXI-Lite base address `0x40000000`. Bit/HWH artifacts were
produced, but routed timing did not close: WNS was reported as `-0.616 ns` at
100 MHz. See `docs/analysis/rx_timing_violation_analysis.md`.

## Open Questions

- The RX committed FIFO and candidate payload staging memory should be
  refactored into BRAM/FIFO-style structures before trusting the generated RX
  PYNQ overlay timing.

## Modification Log

### 2026-06-16

- Synced the PC-B RX PYNQ overlay flow back to WSL. The new Vivado scripts add
  the missing BD/IP instantiation around `pynq_spi_link_rx_top` and export
  `spi_link_rx_pynq.bit/.hwh`.
- No RX RTL source changed during the sync. PC-B timing analysis points to the
  deep register-array RX FIFO/staging buffers in `spi_link_rx_top` as the next
  RTL item to fix.

### 2026-06-14

- Added a wrapper-level `ila_0` instance for PYNQ board debug. The probe map
  matches the RX board wrapper: SPI pins plus `dbg_rx_valid/dbg_rx_data`,
  `dbg_packet_done`, and ACK event/data signals.
- Verified with local Icarus compile using a temporary `ila_0` stub.

### 2026-06-14

- Added wrapper-local payload status/data registers so committed RX payload is
  accessible from PYNQ software instead of being discarded with
  `rx_payload_ready=1'b1`.
- Added one-byte holding/backpressure logic between `spi_link_rx_top` and the
  AXI-Lite payload read/pop registers.
- Verified project compile indirectly through
  `IVERILOG=/home/lucas/tools/iverilog/usr/bin/iverilog VVP=/home/lucas/tools/iverilog/usr/bin/vvp ./sim/run_cpu_managed_sim.sh`,
  which prints `PASS`. No dedicated AXI-Lite wrapper testbench has been run.
