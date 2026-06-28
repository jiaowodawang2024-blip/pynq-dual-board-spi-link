# spi_link_rx_lane

## Current Intent

One hardware-managed SPI RX lane for the dual-RX DMA path. It keeps the
existing TX packet and poll-response protocol, but moves the ACK decision into
RTL: a valid packet is ACKed only after its DDR record has been committed into
the lane packet FIFO.

The lane must not change TX packet bytes or require software ACK_COMMIT. FIFO
or capture backpressure is reported as BUSY, and header/length/CRC failure is
reported as NACK.

## Interface

- Parameters: `LANE_ID`, `MAX_PAYLOAD_LEN`, and `FIFO_DEPTH`.
- SPI slave pins are `spi_cs_n`, `spi_sclk`, `spi_mosi`, `spi_miso`.
- `capture_active` gates accepting new packets.
- The packet FIFO output is a 32-bit record stream with `out_packet_valid`,
  `out_enable`, `out_valid/out_data/out_last/out_ready`.
- Status outputs include RX packet count, accepted record count, ACK/NACK/BUSY
  poll-response counts, CRC/header/payload error counts, FIFO level, and last
  packet ID.

DDR record format is word0 magic `0x5258504B`, word1
`{lane_id, flags, packet_id}`, word2 `{payload_len, record_words}`, word3
`{pattern_type, 8'h00, received_crc}`, then payload bytes packed big-endian in
32-bit words. The final payload word is masked from per-slot tail metadata so
bytes beyond the declared payload length are zero on AXI-Stream.

## Timing and Reset

All logic is synchronous to `clk` with active-low `rst_n`. The SPI pins are
sampled by the existing `spi_slave_phy`. The lane uses a fixed two-slot packet
buffer sized for the current 96-byte maximum payload. Payload bytes are written
directly into the allocated slot while the SPI packet is received; on
header/length/CRC success, metadata is committed and the slot becomes visible
to the arbiter. Poll responses return ACK immediately after that successful
slot commit, NACK for header/length/CRC failure, and BUSY when capture is
inactive or both slots are unavailable.

## Verification Status

Local Icarus on 2026-06-22 compiled the dual RX path and passed:
`./sim/run_dual_rx_dma_sim.sh`, `+AXIS_BACKPRESSURE`, and
`+PACKETS_PER_LANE=32`.

Local Icarus on 2026-06-24 passed the mixed-clock default, AXIS-backpressure,
16-packet/lane busy-stress, and multiple nonzero phase-offset cases after the
RX timing changes.

Fujitsu VCS on 2026-06-22 passed default 8 packet/lane, `+AXIS_BACKPRESSURE`,
`+PACKETS_PER_LANE=32`, and `+FULL_720X4` with 2880 packets per lane and
155520 AXI words.

## Open Questions

- A focused FIFO-full/BUSY stress scenario still needs a shorter deterministic
  testbench stimulus. Clean and AXIS backpressure scenarios pass, but the
  abandoned first FIFO-full stimulus was too slow because software poll timing
  dominated the run.

## Modification Log

### 2026-06-24

- Kept the SPI PHY and the 50 MHz SCLK generation/sampling behavior unchanged.
- Replaced the parser's wide payload-index dependency in payload storage with
  lane-local byte, word, and bounded byte-count state.
- Moved payload storage writes into a dedicated clocked process. Slot-valid
  state, rather than clearing payload memory, prevents stale data from being
  exposed after clear or abort.
- Replaced output payload-address subtraction with a payload-address register
  and split record header/payload selection into low-bit header and high-bit
  payload decisions to shorten the 200 MHz AXIS output path.
- A PC-B routed run improved from the earlier `WNS=-0.422 ns/TNS=-49.697 ns`
  to a five-endpoint `WNS=-0.218 ns/TNS=-0.433 ns` iteration before the final
  output-path rebuild. The final rebuild was running when PC-B SSH became
  unreachable; do not publish its generated bitstream until the routed report
  can be read and confirms timing closure.

### 2026-06-23

- Replaced the old candidate payload buffer plus large committed record FIFO
  with a fixed two-slot packet buffer sized for `MAX_PAYLOAD_LEN=96`.
- Preserved the DDR record word format and lane/arbiter streaming interface,
  while removing `record_mem_q`, `candidate_pending_q`, and `commit_busy_q`.
- Kept the existing ACK/NACK/BUSY policy except that accepted packets now ACK
  as soon as their slot metadata is committed, rather than after a multi-cycle
  record copy.
- Local Icarus checks passed: default `run_dual_rx_dma_sim.sh`,
  `+AXIS_BACKPRESSURE`, and `+PACKETS_PER_LANE=32`.

### 2026-06-22

- Added the lane module for the two-TX-to-one-RX DMA design.
- Implemented parser/CRC/pattern reuse, candidate payload staging, DDR record
  packing, per-lane packet FIFO, and hardware-managed ACK/BUSY/NACK poll
  responses.
- Verified through the local and Fujitsu dual RX DMA simulations listed above.
