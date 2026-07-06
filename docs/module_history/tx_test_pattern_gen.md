# tx_test_pattern_gen

## Current Intent

Generates deterministic payload bytes for TX link-test packets.

## Interface

Start/config inputs are `start`, `packet_id`, `payload_len`, and
`pattern_type`; output is a valid-ready payload byte stream with `payload_last`.

## Timing and Reset

Synchronous to `clk` with active-low reset. Payload index resets on `start` and
advances on valid-ready handshakes. The final payload index is registered at
`start` so `payload_last` does not depend on a live `payload_len - 1` compare
in the byte-stream path.

## Verification Status

Covered by `tb/tb_spi_link_two_fpga.v`; Icarus simulation PASS on 2026-05-31.

## Open Questions

- PRBS7 pattern is a simple placeholder in v1.

## Modification Log

### 2026-07-02

- Added registered `payload_last_idx_q` loaded from `payload_len - 1` at
  `start`. `payload_last` now compares `index_q` against this predecoded value,
  preserving stream behavior while shortening the 200 MHz TX builder timing
  path.
- Covered by final `spi_link_tx_top` verification: default, drift/backpressure
  stress, and full `+FULL_720X4` dual-RX DMA simulations all passed on
  2026-07-02.

### 2026-05-31

- Added increment, fixed-value, and placeholder PRBS7 payload generation.
