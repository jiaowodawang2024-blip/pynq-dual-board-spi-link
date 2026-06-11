# rx_stat_counter

## Current Intent

RX-side counters for packet results and error categories.

## Interface

One-cycle event/error inputs update 32-bit counters and last packet/error
registers. `clear` resets counters.

## Timing and Reset

Synchronous to `clk` with active-low reset.

## Verification Status

Covered by `tb/tb_spi_link_two_fpga.v`; Icarus simulation PASS on 2026-05-31.

## Open Questions

- `bit_error_cnt` is reserved as zero in v1.

## Modification Log

### 2026-05-31

- Added RX statistic counters and last-error capture.
