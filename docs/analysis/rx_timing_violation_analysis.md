# RX Timing Violation Analysis

Date: 2026-06-16

## Summary

The current RX PYNQ overlay timing violation is not caused by an overly aggressive 200 MHz core clock. The implemented design report shows the main PL clock as `clk_fpga_0 = 10.000 ns`, or 100 MHz.

The violation is caused mainly by the RX buffer/FIFO RTL structure. A large packet FIFO and staging memory are described as register arrays with variable-index reads and writes. Vivado implements these structures mostly as flip-flops, LUT muxes, and wide decode/enable networks instead of compact BRAM/FIFO resources. This creates very high slice usage, many unique control sets, and long routing-dominated timing paths.

## Key Timing Result

From the routed timing summary:

```text
Clock: clk_fpga_0
Period: 10.000 ns
Frequency: 100.000 MHz

WNS: -0.616 ns
TNS: -780.451 ns
Failing setup endpoints: 4788
```

The worst failing paths are synchronous paths inside `clk_fpga_0`, not clock-domain crossing paths.

Example worst path:

```text
Source:
  commit_rd_ptr_q_reg[2]_rep__4

Destination:
  rx_fifo_data_q_reg[3192][4]

Data Path Delay:
  10.378 ns
  logic: 1.769 ns, 17.045%
  route: 8.609 ns, 82.955%

Logic Levels:
  6, LUT6=2 MUXF7=2 MUXF8=2
```

This means the path is dominated by routing delay, not deep logic.

## Main RTL Cause

The problematic structures are in:

```text
D:\Task\Unfinished\Prj\pynq\pynq-dual-board-spi-link\rtl\spi_link_rx_top.v
```

Relevant declarations:

```verilog
reg [7:0]  candidate_mem_q [0:MAX_ARQ_PAYLOAD_LEN-1];
reg [7:0]  rx_fifo_data_q [0:RX_FIFO_DEPTH-1];
reg        rx_fifo_last_q [0:RX_FIFO_DEPTH-1];
```

With the current parameters:

```text
RX_FIFO_DEPTH = 4096
MAX_ARQ_PAYLOAD_LEN = 1024
```

The RX FIFO alone contains:

```text
rx_fifo_data_q: 4096 x 8 bits
rx_fifo_last_q: 4096 x 1 bit
```

The commit path writes data using variable-index memory access:

```verilog
rx_fifo_data_q[rx_fifo_wr_ptr_q] <= candidate_mem_q[commit_rd_ptr_q];
rx_fifo_last_q[rx_fifo_wr_ptr_q] <= commit_last_byte_w;
commit_rd_ptr_q <= commit_rd_ptr_q + 11'd1;
```

The output path also uses variable-index reads:

```verilog
rx_payload_data_q <= rx_fifo_data_q[rx_fifo_rd_ptr_q];
rx_payload_last_q <= rx_fifo_last_q[rx_fifo_rd_ptr_q];
```

Vivado did not infer these as efficient BRAM-backed memories for the timing-critical RX FIFO datapath. Instead, it generated a large distributed register/mux/decode structure.

## Resource Evidence

From utilization:

```text
Slice LUTs:       23669 / 53200 = 44.49%
Slice Registers: 49140 / 106400 = 46.18%
Slices:          12584 / 13300 = 94.62%
Unique control sets: 5321
Block RAM tiles: 22 / 140 = 15.71%
```

The important number is slice usage: `94.62%`.

Even though LUT and FF utilization look moderate, the design is nearly out of usable slices. This is consistent with many small flip-flop arrays and many independent enable/reset/control-set combinations.

The BRAM count does not indicate that the large RX FIFO has been implemented efficiently in BRAM. The existing BRAM usage is likely dominated by debug/ILA trace memory.

## Vivado Methodology Warnings

The routed methodology report includes:

```text
ULMTCS-2: Control Sets use limits require reduction
LUTAR-1: LUT drives async reset alert
TIMING-18: Missing input or output delay
PDRC-190: Suboptimally placed synchronized register chain
```

The most relevant warning for this timing issue is:

```text
ULMTCS-2: Unique control sets = 5321
```

High control-set count makes packing and placement much harder, especially when the design already has a very large register-based FIFO.

The `LUTAR-1` warning is also worth fixing because a LUT-generated asynchronous reset/clear can glitch and can create poor implementation results. However, the worst setup paths are primarily caused by the RX FIFO/register-array structure.

## Implementation Log Evidence

Vivado `phys_opt_design` repeatedly tried to optimize and replicate nets around the RX FIFO:

```text
rx_fifo_rd_ptr_q_reg[1] replicated 53 times
rx_fifo_rd_ptr_q_reg[0] replicated 53 times
commit_rd_ptr_q_reg[...] optimized/re-placed
rx_fifo_data_q_reg[...] repeatedly re-placed/optimized
```

This indicates that the tool is fighting high fanout and physically spread-out FIFO logic. The remaining negative slack after these optimizations confirms that this is a structural RTL issue rather than a simple placement seed issue.

## Conclusion

The current RX timing violation is caused by an inefficient deep FIFO/buffer implementation:

1. `rx_fifo_data_q`, `rx_fifo_last_q`, and `candidate_mem_q` are inferred as large FF/LUT structures.
2. Variable-index reads and writes generate large mux/decode networks.
3. `commit_rd_ptr_q` and FIFO pointer/control signals fan out across thousands of registers.
4. Slice utilization reaches about 95%, causing routing congestion.
5. The worst timing paths are routing-dominated, with route delay around 83% of the data path.

The design should not fail timing at 100 MHz for normal compact RAM/FIFO structures. The violation is therefore a design-structure problem, not a fundamental clock-frequency problem.

## Recommended Fixes

Recommended RTL changes:

1. Replace `rx_fifo_data_q` and `rx_fifo_last_q` with a real synchronous FIFO.
   - Preferred: `xpm_fifo_sync`.
   - Alternative: explicit BRAM-based circular FIFO.

2. Pack data and last flag together.
   - Example FIFO width: 9 bits, `{last, data[7:0]}`.

3. Replace `candidate_mem_q` with synchronous BRAM-style RAM if the full 1024-byte staging buffer is still needed.

4. Avoid asynchronous reset on large data memories.
   - Reset pointers, counters, and valid bits.
   - Do not reset every entry of large RAM/FIFO arrays.

5. Reduce unique control sets.
   - Prefer synchronous reset for normal datapath registers.
   - Avoid generated async clears from LUT logic.

6. Keep ILA optional or reduce ILA depth for production builds.
   - ILA is not the primary failing path here, but it consumes BRAM and placement/routing resources.

Expected effect:

```text
Slice usage should drop substantially.
Unique control sets should drop.
RX FIFO paths should become local BRAM/FIFO paths.
Timing at 100 MHz should close comfortably.
200 MHz may become realistic after the FIFO/RAM structure is fixed.
```
