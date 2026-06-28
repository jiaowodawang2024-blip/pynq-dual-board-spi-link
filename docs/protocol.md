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

SPI mode is mode 0, MSB first.

In legacy automatic mode, `CS_N` remains low for the packet and immediate ACK
phase. TX sends one dummy byte after the packet; RX returns:

- `0x79`: ACK
- `0x1F`: NACK

In CPU-managed ARQ mode, the packet transfer ends after the CRC bytes. TX later
sends a three-byte response poll command:

| Byte | Value |
|---|---|
| 0 | `0xC3` poll magic |
| 1 | `0xA7` poll command |
| 2 | dummy byte used to receive response |

RX returns one of:

- `0x79`: ACK, software accepted the packet
- `0x1F`: NACK, software dropped the packet
- `0x3C`: BUSY, no final response is ready or RX cannot commit yet

## TX Register Map

| Offset | Name | Description |
|---|---|---|
| `0x00` | CTRL | bit0 legacy start, bit1 clear statistics, bit2 software reset, bit3 build packet, bit4 send once, bit5 accept packet, bit6 retry packet, bit7 drop packet, bit8 poll response |
| `0x04` | CFG0 | payload length |
| `0x08` | CFG1 | packet count |
| `0x0C` | CFG2 | pattern, bit8 legacy retry enable, bit9 CPU-managed enable, bit10 FIFO-only timing variant marker on TX readback, bits15:12 maximum retry |
| `0x10` | SPI_CFG | SPI half-period divider |
| `0x14` | TIMEOUT_CFG | ACK/poll timeout |
| `0x18` | STATUS | bit0 busy, bit1 done, bit2 error, bit3 waiting/polling response, bit4 packet ready, bit5 packet sent, bit6 result ready, bit7 ACK, bit8 NACK, bit9 timeout, bit10 BUSY response, bit11 invalid response, bit12 build busy, bit13 send busy, bit14 poll busy, bit15 CPU-managed |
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
| `0x48` | LAST_TEST_CYCLES | legacy automatic run timing |
| `0x4C` | MAX_TEST_CYCLES | maximum legacy run timing |
| `0x50` | OVER_TIME_LIMIT_CNT | legacy timing over-limit count |
| `0x54` | TX_BUFFER_LEVEL | CPU-managed TX staging bytes in use |
| `0x58` | TX_BUFFER_SPACE | CPU-managed TX staging bytes free |
| `0x5C` | LAST_RESPONSE_CODE | last CPU-managed poll response byte |

## RX Register Map

| Offset | Name | Description |
|---|---|---|
| `0x00` | CTRL | bit0 clear statistics, bit1 software reset, bit2 legacy run start, bit3 legacy run abort, bit4 ACK_COMMIT, bit5 ACK_ONLY, bit6 NACK_DROP, bit7 BUSY_HOLD, bit8 CLEAR_RESPONSE |
| `0x04` | STATUS | bit0 active, bit1 response ACK, bit2 response NACK, bit3 response BUSY, bit4 pending header error, bit5 pending length error, bit6 pending CRC error, bit7 poll mode, bit8 FIFO not empty, bit9 packet pending, bit10 pending checks OK, bit11 response valid, bit12 commit busy, bit13 no FIFO space, bit14 CPU-managed |
| `0x0C` | CFG2 | pattern and CPU-managed enable bit9 |
| `0x20`...`0x4C` | legacy counters | packet, ACK/NACK, CRC/header/sequence/payload/byte/bit errors and last-error metadata |
| `0x50` | RUN_ACK_COUNT | legacy run ACK count |
| `0x54` | LIFETIME_ACK_COUNT | cumulative legacy ACK count |
| `0x58` | PENDING_META | CPU-managed pending flags, response code, and packet ID |
| `0x5C` | PENDING_LEN | CPU-managed pending length and state bits |
| `0x60` | RX_FIFO_LEVEL | committed output FIFO bytes held internally |
| `0x64` | RX_FIFO_SPACE | committed output FIFO free bytes |
| `0x68` | RX_ACK_COMMIT_CNT | accepted commit command count |
| `0x6C` | RX_BUSY_DROP_CNT | `{BUSY_HOLD[15:0], NACK_DROP[15:0]}` |

The PYNQ RX wrapper also implements local AXI-Lite payload registers:

| Offset | Name | Description |
|---|---|---|
| `0x80` | RX_PAYLOAD_STATUS | bit0 payload byte valid, bit1 byte is packet-last |
| `0x84` | RX_PAYLOAD_DATA | read/pop one byte, `{last, data[7:0]}` |

## RX Run State

In CPU-managed mode, RX does not enforce packet sequence or payload pattern.
Hardware checks header, length, and CRC, stores a valid candidate payload, and
waits for software to choose the response. Invalid candidates do not enter the
commit path and should be answered with NACK_DROP or left BUSY.

In legacy automatic mode, RX accepts the expected packet ID, idempotently ACKs a
duplicate of the last ACKed packet, and accepts a fully valid packet 0 as a
new-run resynchronization candidate. Invalid candidates do not advance sequence
state. With the default parameters, RX resets only run state after 360
successful unique packets while statistic counters remain cumulative.
