# rx_pattern_checker

## Current Intent

Checks RX payload bytes against the deterministic pattern selected by
`pattern_type`.

## Interface

Inputs: packet fields, payload valid/data/index. Outputs sticky
`payload_error` for current packet and cumulative byte mismatch event count.

## Timing and Reset

Synchronous to `clk` with active-low reset. Per-packet sticky error clears on
`start`.

## Verification Status

Covered by `tb/tb_spi_link_two_fpga.v`; Icarus simulation PASS on 2026-05-31.

## Open Questions

- PRBS7 checking mirrors the placeholder generator and is not a final BER
  metric.

## Modification Log

### 2026-05-31

- Added payload pattern checker for increment and fixed-value patterns.
