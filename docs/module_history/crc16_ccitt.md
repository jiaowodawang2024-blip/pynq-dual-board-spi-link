# crc16_ccitt

## Current Intent

Combinational byte-step CRC16-CCITT helper for TX packet generation and RX
packet checking.

## Interface

`crc_in`, `data_in`, and `crc_out`. Polynomial is `16'h1021`, non-reflected.
Initial value is supplied by the caller, normally `16'hFFFF`.

## Timing and Reset

Pure combinational logic; no clock or reset.

## Verification Status

Covered by `tb/tb_spi_link_two_fpga.v`; Icarus simulation PASS on 2026-05-31.

## Open Questions

- None recorded.

## Modification Log

### 2026-05-31

- Added CRC16 helper for the two-FPGA SPI link demo.
