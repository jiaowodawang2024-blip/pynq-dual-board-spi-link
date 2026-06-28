# ila_tx_ack_stub

## Current Intent

Synthesis-only empty declaration for builds that intentionally omit the TX ACK
ILA core. It lets timing-clean/non-debug Vivado runs resolve an old or optional
`ila_tx_ack` instance without pulling in debug logic.

## Interface

The stub matches the 22-probe `ila_tx_ack` configuration used by
`spi_link_tx_top`: external SPI pins, TX state, ACK sample/shift/detect signals,
receive byte status, packet ID, timeout count, and ACK gap count.

## Timing and Reset

The stub has only the ILA clock and probe inputs. It models no logic and is not
marked as a black box in the timing-clean flow, so Vivado can optimize the
debug-only instance away when the real ILA IP is not present.

## Verification Status

Used by `vivado/scripts/add_tx_ack_ila_build.tcl` on 2026-06-11 to regenerate
the TX PYNQ bitstream. The OOC checkpoint retained one `ila_tx_ack` black box,
the top-level flow stitched the real ILA DCP into that cell, and bitgen
completed successfully with 0 errors.

2026-06-23: Local Windows Vivado timing-clean TX build used the empty-stub
variant in a fresh project flow. The build reached routed bitgen without
black-box DRC errors, but final setup timing failed, so no overlay artifact was
published.

## Open Questions

- None recorded.

## Modification Log

### 2026-06-23

- Removed the `black_box`/`syn_black_box` attributes so timing-clean builds can
  resolve and remove the optional ACK ILA instance when the real debug IP is
  omitted.

### 2026-06-11

- Added the stub to the repository so the TX ACK ILA bitstream generation flow
  does not depend on an untracked `E:/Xilinx/rtl/ila_tx_ack_stub.v` file.
