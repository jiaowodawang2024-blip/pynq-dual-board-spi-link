# rx_packet_parser

## Current Intent

Parses RX SPI byte stream into packet fields, payload bytes, and received CRC.

## Interface

Consumes `rx_valid/rx_data` plus `cs_active`. Outputs packet start/done,
header/length errors, parsed fields, payload stream, CRC update bytes, and
received CRC for checking.

## Timing and Reset

Synchronous FSM with active-low reset. Parser resets at CS_N frame start and
returns to idle when CS_N is inactive.

## Verification Status

Covered by `tb/tb_spi_link_two_fpga.v`; Icarus simulation PASS on 2026-05-31.

## Open Questions

- None recorded.

## Modification Log

### 2026-06-24

- Replaced `payload_index == payload_len - 1` with a payload-remaining
  counter. The externally visible payload index remains unchanged for the
  pattern checker, while the payload-end state transition no longer depends on
  a 16-bit subtract-and-compare chain.
- Covered by the dual RX mixed-clock Icarus default, backpressure, busy-stress,
  and phase-offset regressions.

### 2026-05-31

- Added fixed packet-format parser with payload index alignment for checker
  timing.
