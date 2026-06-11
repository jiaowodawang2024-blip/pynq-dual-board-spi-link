# SPI Link Protocol

## Packet Format

| Bytes | Field |
|---|---|
| 0 | `0xA5` |
| 1 | `0x5A` |
| 2-3 | packet ID, big-endian |
| 4-5 | payload length, big-endian |
| 6 | pattern type |
| 7... | payload |
| final 2 | CRC16-CCITT, big-endian |

CRC uses initial value `0xFFFF`, polynomial `0x1021`, and covers the header and
payload but not the received CRC bytes.

SPI mode is mode 0, MSB first. `CS_N` remains low for the packet and the ACK
phase. TX sends one dummy byte after the packet; RX returns:

- `0x79`: ACK
- `0x1F`: NACK

## TX Register Map

| Offset | Name | Description |
|---|---|---|
| `0x00` | CTRL | bit0 start, bit1 clear statistics, bit2 software reset |
| `0x04` | CFG0 | payload length |
| `0x08` | CFG1 | packet count |
| `0x0C` | CFG2 | pattern, retry enable, maximum retry |
| `0x10` | SPI_CFG | SPI half-period divider |
| `0x14` | TIMEOUT_CFG | ACK timeout |
| `0x18` | STATUS | busy, done, error, waiting ACK |
| `0x20` | TX_PACKET_CNT | logical packet count |
| `0x24` | TX_ATTEMPT_CNT | transmission attempt count |
| `0x28` | ACK_CNT | ACK count |
| `0x2C` | NACK_CNT | NACK count |
| `0x30` | TIMEOUT_CNT | timeout count |
| `0x34` | RETRY_CNT | retry count |
| `0x38` | MAX_RETRY_FAIL_CNT | packets exhausted retry limit |
| `0x3C` | CURRENT_PACKET_ID | current packet ID |
| `0x40` | LAST_FAIL_PACKET_ID | last failed packet ID |
| `0x44` | LAST_RX_STATUS | response byte and validity flags |

Additional timing counters are exposed by the current TX RTL and read by
`pynq_spi_tx_control.py`.

## RX Run State

RX accepts the expected packet ID, idempotently ACKs a duplicate of the last
ACKed packet, and accepts a fully valid packet 0 as a new-run resynchronization
candidate. Invalid candidates do not advance sequence state.

With the default parameters, RX resets only run state after 360 successful
unique packets. Statistic counters remain cumulative.
