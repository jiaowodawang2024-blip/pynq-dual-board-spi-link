# rx_dual_packet_arbiter

## Current Intent

Merges two lane packet-record streams into one AXI-Stream output. Arbitration is
packet-granular round-robin: once a lane is selected, all words of that packet
record are sent before the arbiter considers the other lane.

The module must not assert AXI-Stream TLAST per packet. For AXI DMA simple-mode
S2MM, TLAST is asserted only on the last word of the bounded capture.

## Interface

- Control inputs: `capture_start`, `capture_abort`, `clear`, and
  `expected_records`.
- Each lane provides `lane*_packet_valid`, `lane*_word_valid/data/last` and
  receives `lane*_enable` plus `lane*_word_ready`.
- AXI-Stream master output is 32-bit `m_axis_tdata`, `m_axis_tkeep=4'hF`,
  `m_axis_tvalid/tready/tlast`.
- Status outputs are `capture_active`, `capture_done`, `records_sent`,
  `axis_word_count`, and `selected_lane`.

## Timing and Reset

All logic is synchronous to `clk` with active-low reset. `capture_start` resets
the record and word counters and starts a bounded run if `expected_records` is
nonzero. The arbiter updates `records_sent` only on the final word of a packet
record.

## Verification Status

Local Icarus on 2026-06-22 passed clean, AXIS backpressure, and 32 packet/lane
dual RX DMA simulations.

Fujitsu VCS on 2026-06-22 passed default, AXIS backpressure, 32 packet/lane,
and full 720*4 packet/lane simulations. The full run reported 5760 records and
155520 AXI words.

## Open Questions

- No arbitration correctness issue is known. Future testing should add an
  explicit simultaneous packet-ready assertion around lane selection.

## Modification Log

### 2026-06-24

- Latched the selected record's final-record state so AXIS TLAST remains stable
  across `TVALID && !TREADY`.
- Replaced the selection-time 32-bit increment-and-compare with a 32-bit
  remaining-record counter. `records_sent` remains the externally reported
  count; only final-record detection uses the remaining count.
- Mixed-clock Icarus regressions passed for default, DMA backpressure,
  16-packet/lane busy-stress, and phase-offset traffic.

### 2026-06-22

- Added packet-level round-robin arbitration for two RX lane record FIFOs.
- Added bounded-capture TLAST generation for AXI DMA S2MM simple mode.
- Verified with local Icarus and Fujitsu VCS dual RX DMA simulations.
