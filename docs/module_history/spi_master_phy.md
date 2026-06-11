# spi_master_phy

## Current Intent

Synthesizable SPI master PHY for the demo. It supports SPI mode 0, MSB-first,
and multi-byte frames using `tx_last`.

## Interface

Byte interface: `tx_valid`, `tx_ready`, `tx_data[7:0]`, `tx_last`, `tx_done`,
`rx_valid`, `rx_data[7:0]`. `rx_sample_valid`/`rx_sample_bit` expose each MISO
bit sampled on SCLK rising edges for ACK/NACK sequence detection. SPI pins:
`cs_n`, `sclk`, `mosi`, `miso`. `clock_div[15:0]` controls SCLK half-period in
core clocks.

## Timing and Reset

Synchronous to `clk` with active-low reset. `tx_ready` is high between bytes.
`cs_n` is asserted for the whole frame until the byte accepted with `tx_last`.
MISO is sampled on SCLK rising edges and MOSI updates after falling edges.

## Verification Status

Covered by `tb/tb_spi_packet_tx_engine.v`; Icarus simulation PASS on
2026-05-28. Root two-FPGA demo simulation PASS on 2026-05-31.

Root two-FPGA demo simulation PASS on 2026-06-04 after adding MISO sample
outputs for TX ACK/NACK sequence detection.

Root two-FPGA demo simulation PASS on 2026-06-07 with testbench ACK diagnostics.
The scan confirmed the master samples the expected ACK byte at 0 clk MISO delay
and samples shifted bytes when a synthetic MISO delay is inserted.

Root two-FPGA demo simulation PASS on 2026-06-07 with the exact 360-frame
retry timing case using `spi_clock_div=200`. The TX top now waits for
`spi_master_phy` ready before counting the ACK turnaround gap.

## Open Questions

- None recorded.

## Modification Log

### 2026-05-28

- Added initial mode-0 byte PHY.

### 2026-05-31

- Reworked root-demo PHY to support whole-frame CS_N and `tx_last` for packet
  plus ACK phase transfers.

### 2026-06-04

- Added `rx_sample_valid` and `rx_sample_bit` outputs that pulse/report each
  MISO bit sampled on SPI mode-0 rising edges.

### 2026-06-07

- Verified the existing per-bit MISO sample outputs with testbench ACK-delay
  diagnostics. No PHY RTL behavior changed.
- Verified the master ready indication is the correct boundary for starting the
  TX top's ACK turnaround gap under slow SPI clock division. No PHY RTL
  behavior changed.
