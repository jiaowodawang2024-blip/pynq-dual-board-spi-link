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

## Open Questions

- A future Vivado BD update is still required before the RX PYNQ wrapper can
  be used as a generated PYNQ overlay.

## Modification Log

### 2026-06-14

- Added wrapper-local payload status/data registers so committed RX payload is
  accessible from PYNQ software instead of being discarded with
  `rx_payload_ready=1'b1`.
- Added one-byte holding/backpressure logic between `spi_link_rx_top` and the
  AXI-Lite payload read/pop registers.
- Verified project compile indirectly through
  `IVERILOG=/home/lucas/tools/iverilog/usr/bin/iverilog VVP=/home/lucas/tools/iverilog/usr/bin/vvp ./sim/run_cpu_managed_sim.sh`,
  which prints `PASS`. No dedicated AXI-Lite wrapper testbench has been run.
