# tx_test_pattern_gen

## Current Intent

Generates deterministic payload bytes for TX link-test packets.

## Interface

Start/config inputs are `start`, `packet_id`, `payload_len`, and
`pattern_type`; output is a valid-ready payload byte stream with `payload_last`.

## Timing and Reset

Synchronous to `clk` with active-low reset. Payload index resets on `start` and
advances on valid-ready handshakes.

## Verification Status

Covered by `tb/tb_spi_link_two_fpga.v`; Icarus simulation PASS on 2026-05-31.

## Open Questions

- PRBS7 pattern is a simple placeholder in v1.

## Modification Log

### 2026-05-31

- Added increment, fixed-value, and placeholder PRBS7 payload generation.
