# ila_tx_ack_stub

## Current Intent

Synthesis-only black-box declaration for the TX ACK ILA core used when
rebuilding the TX PYNQ module-reference OOC checkpoint outside the full Vivado
project. The real `ila_tx_ack` IP DCP is stitched into the synthesized top-level
design before implementation.

## Interface

The stub matches the 22-probe `ila_tx_ack` configuration used by
`spi_link_tx_top`: external SPI pins, TX state, ACK sample/shift/detect signals,
receive byte status, packet ID, timeout count, and ACK gap count.

## Timing and Reset

The stub has only the ILA clock and probe inputs. It models no logic; Vivado
preserves the instance as a black box until the real ILA DCP is read into that
cell.

## Verification Status

Used by `vivado/scripts/add_tx_ack_ila_build.tcl` on 2026-06-11 to regenerate
the TX PYNQ bitstream. The OOC checkpoint retained one `ila_tx_ack` black box,
the top-level flow stitched the real ILA DCP into that cell, and bitgen
completed successfully with 0 errors.

## Open Questions

- None recorded.

## Modification Log

### 2026-06-11

- Added the stub to the repository so the TX ACK ILA bitstream generation flow
  does not depend on an untracked `E:/Xilinx/rtl/ila_tx_ack_stub.v` file.
