# rx_crc_checker

## Current Intent

Accumulates CRC16-CCITT for RX packet bytes and compares against received CRC.

## Interface

Inputs: `start`, `crc_en`, `crc_data`, `check_valid`, and `received_crc`.
Outputs `crc_error` and current `crc_value`.

## Timing and Reset

Synchronous to `clk` with active-low reset. `crc_error` is valid immediately
during `check_valid` for ACK generation.

## Verification Status

Covered by `tb/tb_spi_link_two_fpga.v`; Icarus simulation PASS on 2026-05-31.

## Open Questions

- None recorded.

## Modification Log

### 2026-05-31

- Added RX CRC checker.
