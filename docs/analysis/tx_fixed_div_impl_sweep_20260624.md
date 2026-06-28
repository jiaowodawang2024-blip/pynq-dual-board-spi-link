# TX Fixed-Divider 200 MHz Implementation Sweep

Date: 2026-06-24

Scope:
- TX fixed-divider build only.
- RX RTL, RX BD clocks, RX CDC, and RX bitstream flow were not changed.
- SPI lane target remained 50 MHz from the 200 MHz TX clock.

Vivado sweep script:
- `scripts/tx_pynq_fixed_div_impl_sweep_20260624.tcl`
- Windows copy used by Vivado:
  `E:/Xilinx/scripts/tx_pynq_fixed_div_impl_sweep_20260624.tcl`

Report directory:
- `E:/Xilinx/scripts/tryrun_tx_fixed_div_impl_sweep_20260624_191100`

## Results

| Strategy | Place | Phys Opt | Route | Post-route Phys Opt | WNS (ns) | TNS (ns) | Failing Endpoints | Route Errors | Bitgen |
| --- | --- | --- | --- | --- | ---: | ---: | ---: | ---: | --- |
| `baseline_default` | Default | Default | Default | None | -0.734 | -43.662 | 203 | 0 | OK |
| `explore_all` | Explore | Explore | Explore | None | -0.555 | -12.604 | 94 | 0 | OK |
| `extra_post_place_aggr_post` | ExtraPostPlacementOpt | AggressiveExplore | Explore | AggressiveExplore x1 | -0.252 | -11.204 | 90 | 0 | OK |
| `extra_netdelay_no_relax` | ExtraNetDelay_high | AggressiveFanoutOpt | NoTimingRelaxation | AggressiveExplore x1 | -0.371 | -13.159 | 107 | 0 | OK |
| `extra_post_place_more_global` | ExtraPostPlacementOpt | AlternateReplication | MoreGlobalIterations | AggressiveExplore x1 | -0.408 | -34.765 | 192 | 0 | OK |
| `explore_high_delaycost_2post` | Explore | AggressiveExplore | HigherDelayCost | AggressiveExplore x2 | -0.380 | -22.307 | 117 | 0 | OK |

Best physical-only result:
- `extra_post_place_aggr_post`
- WNS `-0.252 ns`, TNS `-11.204 ns`, 90 failing endpoints.
- Routed checkpoint/bit/LTX/report files are in:
  `E:/Xilinx/scripts/tryrun_tx_fixed_div_impl_sweep_20260624_191100/extra_post_place_aggr_post`

## Worst Remaining Paths

The best strategy still fails in path group `clk_fpga_0`.

Representative worst path:
- Source:
  `u_spi_link_tx_top/build_wr_ptr_q_reg[0]_replica`
- Destination:
  `u_spi_link_tx_top/packet_done_is_last_q_reg`
- Slack: `-0.252 ns`
- Data path delay: `5.201 ns`
- Logic levels: 7 (`CARRY4=3`, `LUT4=1`, `LUT6=3`)

Other top failures remain in TX packet/control logic:
- `active_payload_len_q` to packet builder FSM enables.
- `active_timeout_cfg_q` to `timeout_hit_q`.
- `active_packet_num_q` to `current_packet_id_q` enables.
- `packet_mem_rd_addr_q`, `send_rd_ptr_q`, and CPU-managed send/poll control paths.

Route status for the best result had no routing errors:
- 7043 routable nets.
- 7043 fully routed nets.
- 0 nets with routing errors.

## Conclusion

P&R-only closure did not meet timing for the fixed-divider 200 MHz TX build.
The best strategy improved the baseline from WNS `-0.734 ns` to `-0.252 ns`,
but the design still has 90 failing setup endpoints.

The remaining failures are still concentrated in TX non-SPI packet/control
logic, matching the reason to proceed to a split-clock TX architecture if this
design must close timing while preserving the 50 MHz SPI lane.

The next RTL stage should keep the SPI PHY, ACK/NACK sampling, and byte
scheduler in the 200 MHz domain, then move AXI-Lite, packet build/control, and
software-facing status logic to a lower-frequency control domain with explicit
CDC at the packet/command/status boundary.
