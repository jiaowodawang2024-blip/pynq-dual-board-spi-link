# spi_link_tx_fifo_auto_top

## Current Intent

FIFO-only TX timing variant for the dual-board SPI experiment. The implemented
path is internal deterministic byte FIFO, packet staging buffer, SPI packet
send, response poll, retry/drop, and next packet. Legacy pattern generation and
CPU-managed manual packet branches are not instantiated in this module.

## Interface

The external interface matches `spi_link_tx_top`: clock/reset, simplified
register bus, SPI master pins, payload-stream compatibility ports, and
`debug_status`. The payload-stream input is not consumed; `tx_payload_ready`
reflects internal FIFO fill activity for wrapper compatibility.

The existing TX register map is retained. `CTRL.start_test` launches the
FIFO-only batch. `CFG0` supplies payload length, `CFG1` packet count,
`CFG2[7:0]` packet metadata pattern type, `CFG2[15:12]` max retry, and
`TIMEOUT` the response-poll timeout. TX `CFG2[10]` reads back as the
software-visible FIFO-only marker through `simple_reg_if`.

## Timing and Reset

All logic is synchronous to `clk` and active-low `rst_n`. `sw_reset` resets the
TX core while leaving registers alive. `FIXED_SPI_CLOCK_DIV` is passed to
`spi_master_phy`, and runtime TX divider writes remain ignored by
`simple_reg_if`. Retry resends the staging buffer and does not consume new FIFO
bytes.

## Protocol Notes

Packet format remains `A5 5A`, packet ID, payload length, pattern type,
payload, and CRC16-CCITT. After each packet frame, TX polls response using
`C3 A7 00`. `ACK` advances; `BUSY` polls again; `NACK`, invalid response, or
timeout retries up to `max_retry`, then records failure and drops the current
packet before continuing.

## Verification Status

2026-06-24: Reworked the FIFO-only datapath for synchronous block RAM and
passed `sim/run_tx_fifo_auto_sim.sh`. The focused bench covers CRC/order,
NACK and invalid-response retries without FIFO re-consumption, BUSY polls,
timeout/drop, timeout priority over a same-cycle response, and an ACK batch of
5760 packets at payload length 90 with first/last payload checks and final
counters.

2026-06-24: The TX module-reference OOC synthesis inferred one RAMB36E1 for
the 4096x8 FIFO and one RAMB18E1 for the 1024x8 staging buffer; checks also
confirmed no legacy TX hierarchy and no FIFO/staging RAM64 cells. The single
200 MHz `extra_post_place_aggr_post` implementation closed setup timing with
WNS +0.002 ns, TNS 0.000 ns, and zero failing endpoints. Bitgen succeeded and
route status reported zero routing errors. DRC reported zero errors and 44
warnings (REQP-1839/1840 asynchronous-reset controls on BRAM address paths).

2026-06-24: Local Icarus focused FIFO-only simulation passed:
`pynq-dual-board-spi-link/sim/run_tx_fifo_auto_sim.sh`. Coverage includes
multi-packet deterministic payload order and CRC, NACK retry without FIFO
re-consumption, BUSY polling, invalid-response retry, and timeout/drop at the
50 MHz fixed-divider lane setting.

2026-06-24: TX module-reference OOC synthesis completed with no errors or
warnings and no instantiated `tx_packet_builder`, `tx_test_pattern_gen`, or
legacy `spi_link_tx_top` cells. The focused 200 MHz implementation using the
previous best strategy (`ExtraPostPlacementOpt`, `AggressiveExplore`,
`Explore`, then post-route `AggressiveExplore`) completed with bitgen success
and zero routing errors. The signed-off result was WNS -0.767 ns, TNS
-369.315 ns, and 1160 failing setup endpoints. Artifacts are in
`E:/Xilinx/scripts/tryrun_tx_fifo_only_best_impl_20260624_204242`.

## Open Questions

- Timing is worse than the previous multi-mode best result (WNS -0.252 ns,
  TNS -11.204 ns, 90 endpoints). The dominant FIFO-only failures are long
  routed paths through distributed FIFO/staging RAM (`RAMD64E`) and the
  timeout/FSM update chain. The `ram_style = "block"` attributes did not infer
  BRAM; a timing-focused follow-up should use synchronous BRAM-friendly memory
  interfaces and pipeline or narrow the timeout/FSM feedback path.

## Modification Log

### 2026-06-24

- Replaced the asynchronous LUTRAM data path with `sync_sdp_byte_ram`, a
  common-clock registered-read BRAM inference helper with no memory reset.
- Made FIFO-to-staging transfers request/commit in two states and payload
  sends prefetch/send in two states. FIFO data is only consumed on staging
  commit, so retries continue to reuse unchanged staged bytes.
- Replaced the poll-path 32-bit timeout compare with a normalized batch-time
  countdown and registered terminal flag. Timeout keeps priority over a
  simultaneous response.
- Added OOC/implementation Tcl assertions for two BRAM primitives and the
  absence of FIFO/staging RAM64 distributed-memory cells.

- Added initial FIFO-only TX timing variant.
- Kept legacy TX RTL sources in the repository, but moved the PYNQ TX wrapper
  hierarchy to this module for the timing experiment.
- Ran the prior-best implementation strategy directly after aborting the
  broader sweep. Bitgen succeeded, but timing did not close; no hardware smoke
  was run by design.
