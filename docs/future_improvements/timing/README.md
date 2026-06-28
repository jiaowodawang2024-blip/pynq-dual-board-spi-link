# Timing Future Improvements

Date: 2026-06-17

This folder records timing bottlenecks that should be treated as future design
improvements. These notes are intentionally separated from normal build logs:
they describe the current evidence, the likely RTL cause, and the next useful
optimization direction.

## Current Notes

- [TX 200 MHz timing bottlenecks](tx_200mhz_timing_bottlenecks.md)

## Status Snapshot

- TX PYNQ overlay is being evaluated at `clk_fpga_0 = 200 MHz`
  (`5.000 ns` period).
- The current TX resource profile is not LUT/FF/DSP limited. The larger concern
  is timing on several local control paths plus BRAM/placement pressure from the
  deep ILA.
- RX PYNQ 200 MHz routed timing is not yet available in the current workspace.
  The old RX timing analysis under `docs/analysis/` describes an earlier
  register-array FIFO issue and should not be treated as the result of the new
  200 MHz PYNQ overlay build.

## How To Use These Notes

Before spending more time on implementation seeds or extra physical
optimization, check whether the listed RTL structures are still present in the
current source and whether the latest routed timing report points to the same
paths. If a new report moves the worst path somewhere else, update these notes
instead of optimizing stale paths.
