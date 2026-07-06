# Experiment Status 2026-07-06

Current three-board setup:

- TX0: PYNQ-Z2 running `pynq/run_tx_720x4_high_priority.sh`
- TX1: PYNQ-Z2 running the same TX package
- RX: AXU4EVP PetaLinux running `linux/run_rx_720x4_high_priority.sh`

Default profile:

- lanes: `0,1`
- rounds: `720`
- frames per round: `4`
- packets per TX lane: `2880`
- total RX records: `5760`
- payload length: `90`
- TX core clock: `200 MHz`
- TX SPI divider: `1`, modeled as 50 MHz SCLK

Application-level validation:

- DDR records are parsed from physical `0x70000000`.
- Each record is checked for magic, lane id, packet id sequence, payload length,
  record word count, and payload byte pattern.
- DMA/RX counters are checked for expected captured records and AXIS words.
- Per-lane RX packet, accepted, ACK, NACK, CRC, header, payload, and FIFO
  counters are printed in the final report.

Known hardware-counter note:

- The RX RTL payload checker counter can increment for this profile because the
  checker uses an older payload-pattern interpretation.
- `run_rx_dual_dma.py` reports this as `Hardware checker` warning when the DDR
  software payload check passes.
- The application pass/fail result is based on fatal DDR software and DMA/RX
  consistency checks.
