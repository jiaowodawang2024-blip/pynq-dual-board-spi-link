# spi_slave_phy

## Current Intent

Synthesizable SPI mode-0 slave byte PHY for the RX FPGA.

## Interface

SPI pins: `spi_cs_n`, `spi_sclk`, `spi_mosi`, `spi_miso`. Byte receive stream:
`rx_valid`, `rx_data`. ACK transmit preload: `tx_ack_valid`, `tx_ack_data`.

## Timing and Reset

Synchronous to `clk` with active-low reset. External SPI pins are sampled into
the `clk` domain; MOSI is sampled on SCLK rising edges and MISO shifts on
falling edges while CS_N is low.

## Verification Status

Covered by `tb/tb_spi_link_two_fpga.v`; Icarus simulation PASS on 2026-05-31.

Icarus simulation PASS on 2026-06-07 with ACK-delay diagnostics; the slave
preloaded and drove `8'h79` for each clean single-packet diagnostic case.

## Open Questions

- None recorded.

## Modification Log

### 2026-05-31

- Added SPI slave PHY with ACK byte preload for packet response phase.

### 2026-06-07

- Verified ACK preload/drive behavior in the two-FPGA testbench delay scan. No
  PHY RTL behavior changed.
