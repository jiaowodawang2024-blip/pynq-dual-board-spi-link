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
active-low `S_AXI_ARESETN`. The current AXU4EVP BOOT-compatible Vivado BD runs
the RX/core logic, AXI-Lite control, AXI DMA S2MM, and PS HPC0 on `pl_clk0`,
requested at 200 MHz and reported in HWH as `199998001` Hz.

## Verification Status

Syntax-covered by local Icarus compile of the dual RX DMA path on 2026-06-22.
Local Icarus compile was re-run on 2026-06-23 after the fixed TX divider and
simulation snapshot sync. The AXU4EVP PL0-only Vivado flow completed routed
bitstream generation on 2026-07-01 with WNS +1.310 ns, TNS 0.000 ns, no
failing setup endpoints, no inter-clock paths, and no DRC errors.

## Open Questions

- Run AXU4EVP board smoke with the PL0-only BOOT image: first
  `--check-iomem --dry-status` with TX disconnected, then single-lane and
  dual-lane captures after register access is proven safe.

## Modification Log

### 2026-07-01

- Added an AXU4EVP ZynqMP Vivado integration path around the unchanged
  `pynq_spi_link_rx_dual_dma_top` RTL. The first AXU4EVP attempt mirrored the
  PYNQ dual-DMA mixed-clock structure, but the same bring-up pass later changed
  the AXU4EVP BOOT flow to the PL0-only clocking described above.
- Added an AXU4EVP FMC XDC and pin-map validation step for the requested J2/J3
  FMC wiring before bitstream generation. The XDC is static because Vivado
  managed constraints do not support sourcing a Tcl pin-map file during
  implementation.
- Filled the AXU4EVP FMC pin map from the schematic and Vivado part query:
  LA20_P/E1, LA19_P/F2, LA32_P/H9, LA33_P/A2, LA01_P/L7, LA06_P/K8,
  LA05_P/J6, LA10_P/R6, with `LVCMOS18`.
- Added a Linux `/dev/mem` RX dual DMA capture helper and contract header for
  the ALINX PetaLinux BOOT.BIN flow. No RTL register or packet format changed.
- Updated the AXU4EVP Vivado integration to keep AXI DMA S2MM and PS
  `S_AXI_HPC0_FPD` on `pl_clk0` instead of `pl_clk1`. The packaged BOOT flow
  reuses the PRBS demo boot chain, which is known to initialize PL0; depending
  on PL1 can leave the DMA AXI-Lite path unclocked and make Linux register
  reads hang or raise SError. The AXU4EVP HWH guard now rejects published PL1
  clock connections before copying artifacts.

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
