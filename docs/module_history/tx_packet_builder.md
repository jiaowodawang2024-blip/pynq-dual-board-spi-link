# tx_packet_builder

## Current Intent

Builds the packet byte stream from fixed header fields, generated payload, and
CRC16-CCITT.

## Interface

Inputs: `start`, `packet_id`, `payload_len`, `pattern_type`. Output:
`tx_valid/tx_ready`, `tx_data`, and `tx_last` byte stream.

## Timing and Reset

Synchronous FSM with active-low reset. CRC updates on accepted header/payload
bytes and emits CRC high byte then low byte.

## Verification Status

Covered by `tb/tb_spi_link_two_fpga.v`; Icarus simulation PASS on 2026-05-31.

## Open Questions

- None recorded.

## Modification Log

### 2026-05-31

- Added packet builder for the two-FPGA SPI link demo.
