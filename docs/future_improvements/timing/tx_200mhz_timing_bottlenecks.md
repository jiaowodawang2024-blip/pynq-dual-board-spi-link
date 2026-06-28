# TX 200 MHz Timing Bottlenecks

Date: 2026-06-17

## Summary

The TX PYNQ overlay is currently constrained at `clk_fpga_0 = 200 MHz`
(`5.000 ns`). This clock is reasonable for the present SPI architecture because
`spi_clock_div=1` produces a 50 MHz SPI SCLK by toggling SCLK every two core
cycles, giving a four-core-cycle SPI period.

The latest available TX runs show that the design is close but does not yet
meet 200 MHz timing with the deep ACK ILA enabled. The failure is not a global
LUT/FF/DSP resource exhaustion problem. It is mostly a small number of 5 ns
control/datapath limits plus debug-core BRAM and placement pressure.

Do not deploy a TX bitstream from these failing reports.

## Timing Evidence

Latest routed report currently present in the Vivado run directory:

```text
Report:
  E:/Xilinx/spi_link_tx_top/spi_link_tx_top/spi_link_tx_top.runs/impl_1/
  tx_pynq_bd_wrapper_timing_summary_routed.rpt

Clock:
  clk_fpga_0 = 5.000 ns = 200.000 MHz

Result:
  WNS = -0.829 ns
  TNS = -59.088 ns
  failing setup endpoints = 237
```

This report corresponds to the later `buildleft` experiment, which was worse
than the active-config-only version and was rolled back in source.

The better post-physical report still available from the active-config direction
shows the same 200 MHz clock and a smaller violation:

```text
Report:
  E:/Xilinx/spi_link_tx_top/spi_link_tx_top/spi_link_tx_top.runs/impl_1/
  tx_pynq_bd_wrapper_timing_summary_routed_postphys.rpt

Clock:
  clk_fpga_0 = 5.000 ns = 200.000 MHz

Result:
  WNS = -0.290 ns
  TNS = -22.802 ns
  failing setup endpoints = 170
```

The active-config source is the useful baseline to continue from. The later
countdown/build-left experiment should not be re-applied without a fresh timing
reason because it made the routed result worse.

## Bottleneck 1: Dynamic SPI Divider Into PHY Outputs

Worst path in the latest routed report:

```text
Source:
  active_spi_clock_div_q_reg[12]

Destination:
  u_master_phy/mosi_q_reg/D

Data Path Delay:
  5.774 ns
  logic: 1.908 ns, 33.043%
  route: 3.866 ns, 66.957%

Logic Levels:
  8, including CARRY4 and LUT logic
```

Relevant RTL:

```verilog
assign div_limit_w = (clock_div == 16'h0000) ? 16'h0001 : clock_div;
assign div_tick_w  = (div_cnt_q >= div_limit_w);
```

`div_tick_w` directly controls SCLK/MOSI state updates inside
`spi_master_phy`. This is a generic 16-bit dynamic divider path in the same
cycle as the bit-level PHY update. For the current experiment the software
default is fixed to `spi_clock_div=1`, so keeping a fully dynamic compare on the
200 MHz critical PHY path is more general than necessary.

RTL judgement:

- This is a real design improvement opportunity.
- The RTL is functionally valid, but it is over-general for the 200 MHz,
  50 MHz-SPI target.
- The preferred fix is to specialize or pipeline the divider behavior without
  changing the external register interface.

Recommended next changes:

1. Latch `clock_div` only at transaction or byte boundaries, not as a live
   combinational input to every PHY update.
2. Add a fast path for `clock_div == 1` so the 50 MHz SPI mode avoids the
   16-bit compare/carry chain.
3. If software-configurable divider remains required, make the divider limit a
   registered local value and ensure the compare result is not on the same cycle
   as MOSI/SCLK output updates.

## Bottleneck 2: Packet Send Pointer And Packet Length Control

Worst path in the better post-physical report:

```text
Source:
  send_rd_ptr_q_reg[0]

Destination:
  send_rd_ptr_q_reg[1]/CE

Data Path Delay:
  4.949 ns
  logic: 2.670 ns, 53.953%
  route: 2.279 ns, 46.047%

Logic Levels:
  6, including four CARRY4 levels
```

The path passes through packet read-address and send-pointer control logic.
Related RTL includes:

```verilog
if ((send_rd_ptr_q + 13'd1) >= packet_len_q) begin
    ...
end else begin
    send_rd_ptr_d = send_rd_ptr_q + 13'd1;
    packet_mem_rd_addr_d = send_rd_ptr_q[11:0] + 12'd1;
end
```

Similar pressure was also seen around CPU packet build control:

```verilog
assign tx_payload_ready = ... (build_wr_ptr_q < packet_len_q) ...;

if ((build_wr_ptr_q + 13'd1) >= packet_len_q) begin
    ...
end
```

RTL judgement:

- This is a structural timing issue in the packet control loop.
- The design repeatedly computes add-plus-compare results in the same cycle that
  it updates pointer enables and memory read addresses.
- It is not a gross RTL bug, but it has little timing margin at 5 ns.

Recommended next changes:

1. Register one-cycle-ahead `last_byte` flags instead of recomputing
   `(ptr + 1) >= packet_len_q` on the pointer update cycle.
2. Keep packet length and derived terminal count stable for the full packet.
3. Avoid touching the previously tried simple `build_bytes_left_q` countdown
   version without re-analysis; that experiment worsened timing in route.
4. Re-run focused CPU-managed ARQ simulation after any state-machine or pointer
   sequencing change.

## Bottleneck 3: Deep ILA Placement And BRAM Pressure

The 65536-sample ACK ILA is useful for packet-to-poll visibility at 200 MHz, but
it materially changes implementation pressure.

Resource evidence from current TX reports:

```text
Placed utilization:
  Slice LUTs       3768 / 53200  = 7.08%
  Slice Registers  4268 / 106400 = 4.01%
  Block RAM Tile     67 / 140    = 47.86%

Routed/postphys utilization:
  Slice LUTs       3950 / 53200  = 7.42%
  Slice Registers  4457 / 106400 = 4.19%
  Block RAM Tile    129 / 140    = 92.14%
```

This means:

- LUT/FF/DSP resources are not the bottleneck.
- BRAM use can become very high when debug trace memory is included.
- Routing completed and congestion reports did not show a simple global routing
  resource shortage, but the large ILA footprint can make placement and local
  route delay harder.

RTL/debug judgement:

- This is not an RTL functional problem.
- It is a debug architecture tradeoff.
- The ILA should stay at 200 MHz when probing 200 MHz-domain SPI/ACK signals,
  unless proper clock-domain crossing and pulse-stretch/snapshot logic is added.

Recommended next changes:

1. Add an `ILA_DATA_DEPTH` build override so 32768/65536/131072 can be compared
   without editing Tcl.
2. Run one diagnostic 32768-depth build to quantify whether the remaining TX
   timing miss is primarily ILA pressure.
3. If 65536 remains necessary, keep probes narrow and consider splitting slow
   status capture from bit-level SPI capture.
4. Do not clock the same probes with a lower-frequency ILA unless CDC is added
   for pulses, multi-bit buses, and trigger conditions.

## Bottleneck 4: High-Fanout 200 MHz Clock/Debug Load

The current reports show `S_AXI_ACLK`/`clk_fpga_0` fanout in the several
thousand range:

```text
S_AXI_ACLK fanout:
  approximately 4304 to 4699 loads in the available reports
```

The clock network itself is legal, but this reflects the combined top-level,
AXI, debug hub, and ILA load in one 200 MHz domain.

Design judgement:

- This is expected for the current single-clock overlay and debug setup.
- It is not by itself proof that 200 MHz is unreasonable.
- It does mean that adding more 200 MHz debug or broad probes should be treated
  as a timing-risk change.

Recommended next changes:

1. Keep AXI register/control logic out of bit-level PHY critical paths.
2. Keep debug probes as narrow as possible for 200 MHz builds.
3. If a lower-frequency register/debug domain is introduced later, add explicit
   CDC and do not let AXI clock reduction accidentally reduce the SPI PHY clock.

## Items Not Currently The Main Bottleneck

- AXI-Lite register access speed is not the limiting factor for PYNQ Python
  scripts; Linux/Python/MMIO overhead dominates.
- Lowering only a separate AXI-Lite register clock would not materially affect
  script-visible register access speed, but the present overlay uses one shared
  FCLK/core clock. Reducing that shared clock would also reduce SPI core/PHY
  timing unless the design is split into separate domains.
- The old RX FIFO timing analysis is a separate issue. A new RX PYNQ 200 MHz
  routed timing result is still needed before claiming the RX 200 MHz
  bottleneck.

## Practical Next Order

1. Continue from the active-config source baseline, not the rolled-back
   countdown experiment.
2. Add an ILA depth environment override and run a 32768-depth diagnostic build.
3. If timing improves substantially, decide whether to split/reduce debug or
   keep optimizing the 65536 build.
4. If timing remains close but failing, optimize `spi_master_phy` divider
   handling first because it is directly on the 50 MHz SPI PHY path and is
   over-general for `div=1`.
5. Then address send/build pointer terminal-count logic with registered
   last-byte flags.
