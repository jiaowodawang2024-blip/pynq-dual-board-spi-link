# rx_ack_generator

## Current Intent

Maps packet check results to ACK/NACK byte and error type.

## Interface

Inputs are packet done plus header, length, sequence, payload, and CRC error
flags. Outputs `ack_valid`, `ack_data`, `ack_ok`, and `error_type`.

## Timing and Reset

Combinational logic.

## Verification Status

Covered by `tb/tb_spi_link_two_fpga.v`; Icarus simulation PASS on 2026-05-31.

## Open Questions

- None recorded.

## Modification Log

### 2026-05-31

- Added ACK/NACK decision logic.
