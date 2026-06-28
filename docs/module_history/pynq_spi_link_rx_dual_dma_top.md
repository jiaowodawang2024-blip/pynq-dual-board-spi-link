# pynq_spi_link_rx_dual_dma_top

## Current Intent

PYNQ wrapper for the dual SPI RX DMA overlay. It maps AXI-Lite transactions to
`spi_link_rx_dual_top` registers and exposes a 32-bit AXI-Stream master for
Vivado AXI DMA S2MM.

The wrapper is separate from `pynq_spi_link_rx_top` so the existing stable
single-lane CPU-managed overlay remains available.

## Interface

- AXI-Lite slave interface `S_AXI_*` for control/status.
- AXI-Stream master interface `M_AXIS_TDATA/TKEEP/TVALID/TREADY/TLAST`.
- External SPI pins `spi0_*` and `spi1_*`.
- LEDs: capture active, capture done, lane0 active, lane1 active.

## Timing and Reset

The wrapper logic and dual RX/SPI core remain synchronous to `S_AXI_ACLK` with
active-low `S_AXI_ARESETN`. The Vivado BD now runs that core clock at 200 MHz
and inserts an AXIS clock converter before AXI DMA so the DMA/HP0 backend can
run from a 150 MHz FCLK1 domain.

## Verification Status

Syntax-covered by local Icarus compile of the dual RX DMA path on 2026-06-22.
Local Icarus compile was re-run on 2026-06-23 after the fixed TX divider and
simulation snapshot sync. The wrapper has not yet been synthesized in the PC-B
RX Vivado mixed-clock flow.

## Open Questions

- Build the RX dual DMA PYNQ overlay on PC-B and confirm HWH includes
  `axi_dma_0`, `axis_clock_converter_0`, FCLK0 at 200 MHz, and FCLK1 at
  150 MHz.

## Modification Log

### 2026-06-22

- Added AXI-Lite/AXI-Stream PYNQ wrapper around `spi_link_rx_dual_top`.
- Added LED status outputs for quick board bring-up.

### 2026-06-23

- Updated the RX dual DMA Vivado project script for the mixed-clock timing
  plan: FCLK0 drives the RX/SPI core and AXI-Lite at 200 MHz, FCLK1 drives AXI
  DMA S2MM/HP0 at 150 MHz, and `axis_clock_converter_0` bridges the RX record
  AXIS stream into the DMA domain.
- Updated the normal RX dual DMA build HWH guard to expect both clock
  frequencies and the AXIS clock converter.
- Adjusted the PC-B Vivado 2022.2 BD script for that toolchain: enabled
  `PCW_EN_CLK1_PORT`/`PCW_EN_RST1_PORT`, removed the nonexistent AXI DMA
  `s_axis_s2mm_aclk` connection, inserted an AXI protocol converter for the
  AXI4 DMA to AXI3 PS HP0 path, inserted an AXI-Lite clock converter so DMA
  control runs in the 150 MHz DMA domain, and associated the RX `M_AXIS`
  interface with the 200 MHz RX core clock.
- Local mixed-clock Icarus dual RX DMA simulations passed for default,
  backpressure, busy-stress, and four nonzero phase sweep points. The
  all-zero phase sweep point did not finish within the manual wait window.
- PC-B became unreachable over SSH before the final patched RX build could be
  rerun, so the RX bitstream/HWH artifact remains unconfirmed.

### 2026-06-24

- Re-ran the RX dual DMA PYNQ Vivado flow on PC-B. The original repo-local
  build path exceeded Windows' 260-character path limit while saving the
  module-ref XCI, so the RX Vivado scripts now use the shorter
  `D:/Task/Unfinished/Prj/pynq/rxddma_bld` project directory and shorter BD/IP
  instance names.
- The shortened-path run completed synthesis, implementation routing, and
  bitgen. The original HWH guard passed because it checked the requested
  FCLK1 setting, but the generated HWH and timing constraints show actual
  FCLK1/S_AXI_HP0_ACLK at 142.857132 MHz, not the intended 150 MHz. The HWH
  guard now checks actual FCLK1 and HP0 clock frequencies as well.
- The routed timing report failed setup on the 200 MHz RX/core clock: WNS
  -1.283 ns, TNS -424.444 ns, 2339 failing endpoints; hold passed with WHS
  0.047 ns.
- Worst paths are inside the RX 200 MHz core, especially lane parser
  `payload_len_q` to `slot_record_words_q` carry/LUT chains and arbiter
  `records_sent_q` paths into the AXIS clock converter FIFO write side. The
  actual 142.857 MHz DMA/HP0 domain met setup with WNS 0.454 ns.
- The RX build script now checks the routed timing summary before copying
  artifacts, so future timing-failed runs stop before publishing bit/HWH files.
  This run's logs and timing report were pulled to
  `build/vivado/rx_dual_dma_pynq_reports/`.
