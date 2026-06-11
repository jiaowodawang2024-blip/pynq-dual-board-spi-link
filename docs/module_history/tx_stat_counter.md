# tx_stat_counter

## Current Intent

TX-side event counters for packet, attempt, ACK/NACK, timeout, retry, and
max-retry-fail statistics.

## Interface

One-cycle event inputs increment 32-bit counter outputs. `clear` resets all
counters.

## Timing and Reset

Synchronous to `clk` with active-low reset.

## Verification Status

Covered by `tb/tb_spi_link_two_fpga.v`; Icarus simulation PASS on 2026-05-31.

## Open Questions

- None recorded.

## Modification Log

### 2026-05-31

- Added TX statistic counters.
