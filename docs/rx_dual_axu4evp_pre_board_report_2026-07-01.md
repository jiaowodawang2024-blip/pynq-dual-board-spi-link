# RX Dual AXU4EVP Pre-Board Report - 2026-07-01

## Scope

This report covers the current three-board RX bring-up preparation:

- TX boards: two PYNQ-Z2 boards, keeping the existing TX XDC pinout.
- RX board: ALINX AXU4EVP, dual SPI input via the FMC adapter.
- No board programming was performed in this run.

## Worktree

Top-level `/home/lucas/proj/LX_DATA` is not a Git repository. The active repo is
`pynq-dual-board-spi-link`.

Relevant new/modified files:

- `vivado/scripts/create_rx_dual_dma_axu4evp_project.tcl`
- `vivado/scripts/build_rx_dual_dma_axu4evp.tcl`
- `vivado/scripts/package_rx_dual_dma_axu4evp_boot.tcl`
- `vivado/scripts/query_axu4evp_package_pins.tcl`
- `vivado/constraints/rx_dual_dma_axu4evp_fmc.xdc`
- `vivado/constraints/rx_dual_dma_axu4evp_fmc_pins.tcl`
- `linux/rx_dual_dma_contract.h`
- `linux/run_rx_dual_dma.py`
- `docs/axu4evp_rx_dual_dma.md`
- `docs/module_history/pynq_spi_link_rx_dual_dma_top.md`

Existing unrelated untracked PYNQ artifacts remain under `pynq/`.

## Clock Relation

- The two PYNQ TX boards and the AXU4EVP RX PL clock are asynchronous.
- AXU4EVP RX/core logic, AXI-Lite control, AXI DMA S2MM, and PS HPC0 all use
  `pl_clk0`, requested 200.0 MHz, HWH actual `199998001` Hz.
- `PSU__FPGA_PL1_ENABLE` is `0`; the current HWH contains no `pl_clk1` port,
  `pl_clk1` signal name, or `pl_clk1` clock-domain metadata.
- The AXU4EVP HWH guard rejects any `pl_clk1` dependency and requires the
  DMA/control/AXI clock ports to be driven by `zynq_ultra_ps_e_0_pl_clk0`.

## FMC Pin Map

The user-provided FMC mapping was resolved against the AXU4EVB schematic under
`E:/Xilinx/file` and Vivado 2020.1 `xczu4ev-sfvc784-1-i` package query.

| Lane | Signal | FMC LA | Bank signal | PACKAGE_PIN |
| --- | --- | --- | --- | --- |
| lane0/J2 | MOSI | LA20_P | B66_L2_P | E1 |
| lane0/J2 | CS_N | LA19_P | B66_L3_P | F2 |
| lane0/J2 | SCK | LA32_P | B65_L24_P | H9 |
| lane0/J2 | MISO | LA33_P | B66_L8_P | A2 |
| lane1/J3 | MOSI | LA01_P | B65_L13_P | L7 |
| lane1/J3 | CS_N | LA06_P | B65_L22_P | K8 |
| lane1/J3 | SCK | LA05_P | B65_L20_P | J6 |
| lane1/J3 | MISO | LA10_P | B65_L6_P | R6 |

The XDC uses static `PACKAGE_PIN` constraints and `LVCMOS18`.

## RTL Sim Status

Existing local logs under `build/pre_board_verify/logs`:

| Log | Result |
| --- | --- |
| `local_default.log` | PASS |
| `local_axis_backpressure.log` | PASS |
| `local_cdc_stress_busy.log` | PASS |
| `local_async_nominal_drift_backpressure_cdc.log` | PASS |
| `local_full_720x4.log` | PASS, 2880 packets/lane, 5760 total records |
| `local_async_core_backpressure_cdc.log` | incomplete/no PASS marker |
| `local_phase_sweep_default.log` | FAIL at sweep case 0, ACK not received |

Fujitsu RTL regression was not rerun in this session.

## Vivado Implementation Result

Build command used:

```sh
/mnt/c/Windows/System32/cmd.exe /C "cd /D E:\Xilinx && set RX_AXU4EVP_PROJECT_DIR=E:\Xilinx\rxddma_axu4evp_bld&& E:\vivado2020.1\Vivado\2020.1\bin\vivado.bat -mode batch -source //wsl.localhost/Ubuntu-24.04/home/lucas/proj/LX_DATA/pynq-dual-board-spi-link/vivado/scripts/build_rx_dual_dma_axu4evp.tcl"
```

The current PL0-only implementation run completed synthesis, implementation,
`write_bitstream`, report generation, HWH clock metadata checks, and artifact
copy successfully. The HWH guard requires the published AXU4EVP artifact to be
BOOT-compatible with the known PL0-only boot chain.

Current routed reports from the successful run:

- `build/reports/rx_dual_dma_axu4evp/rx_dual_dma_axu4evp_timing_summary_routed.rpt`
- `build/reports/rx_dual_dma_axu4evp/rx_dual_dma_axu4evp_worst_setup_paths.rpt`
- `build/reports/rx_dual_dma_axu4evp/rx_dual_dma_axu4evp_route_status.rpt`
- `build/reports/rx_dual_dma_axu4evp/rx_dual_dma_axu4evp_drc.rpt`
- `build/reports/rx_dual_dma_axu4evp/rx_dual_dma_axu4evp_utilization.rpt`

Timing summary:

| Metric | Value |
| --- | --- |
| WNS | +1.310 ns |
| TNS | 0.000 ns |
| Failing setup endpoints | 0 |
| `clk_pl_0` WNS | +1.310 ns |
| Inter-clock paths | none |
| `**async_default**` WNS | +2.408 ns |

Route status:

- Fully routed nets: 7107/7107.
- Routing errors: 0.

DRC:

- DRC errors: 0.
- Warnings/advisories:
  - `RTSTAT-10`: SmartConnect internal reset nets with no routable loads.
  - `REQP-1935`: AXI DMA internal BRAM NO_CHANGE collision advisory.

Utilization:

| Resource | Used |
| --- | --- |
| Total LUTs | 3821 |
| Logic LUTs | 3429 |
| LUTRAMs | 304 |
| SRLs | 88 |
| FFs | 4495 |
| RAMB36 | 1 |
| RAMB18 | 0 |
| DSP | 0 |

Worst setup paths:

- Worst 5 setup paths are all in the `clk_pl_0` PS HPM0 to AXI-Lite
  SmartConnect control path.
- Worst slack is +1.310 ns.
- Data path delay is about 3.328 ns, with about 43% logic and 57% routing.
- Worst paths are not in RX lane parsing, dual-lane arbiter, or AXIS CDC data
  streaming logic.

## Artifact Status

Current AXU4EVP RX dual DMA artifacts:

- `artifacts/rx/axu4evp/spi_link_rx_dual_dma_axu4evp.bit`
- `artifacts/rx/axu4evp/spi_link_rx_dual_dma_axu4evp.hwh`

The artifact bitstream matches the Vivado implementation output at
`E:/Xilinx/rxddma_axu4evp_bld/rxddma_axu4evp.runs/impl_1/rx_dma_bd_wrapper.bit`.

SHA-256:

- `.bit`: `85d2bb3f5c802ee289e00d9e1fa8361936e85e0129c963aab315d7c4efaedae4`
- `.hwh`: `eb1ed7bf5062b39b8bdb377a60016be880b23249502eb9ca4d6f726184c1bc53`

## BOOT.BIN Status

`vivado/scripts/package_rx_dual_dma_axu4evp_boot.tcl` was updated to use a
Windows-local staging directory under `E:/Xilinx/rx_dual_dma_axu4evp_boot`
when run from Windows Vivado. This avoids bootgen BIF parse failures on WSL UNC
paths.

Generated BOOT artifacts:

- `artifacts/rx/axu4evp/boot/BOOT_rx_dual_dma_axu4evp.BIN`
- `artifacts/rx/axu4evp/boot/rx_dual_dma_axu4evp.bif`

SHA-256:

- `BOOT_rx_dual_dma_axu4evp.BIN`:
  `791134ef8f9317b52f9410f8a8e1ce823c7f76929406360e4595848a4bcb8b3a`
- `rx_dual_dma_axu4evp.bif`:
  `998a8f126b7b240095047fd97854c858d133eafe53a9ebc249beea6ac02623d1`

SD-card deployment is not assumed from the earlier mixed-clock copy. For the
PL0-only artifact, identify the current Windows SD boot partition, back up its
existing `BOOT.BIN`, copy `BOOT_rx_dual_dma_axu4evp.BIN` as `BOOT.BIN`, verify
the copied SHA-256 is
`791134ef8f9317b52f9410f8a8e1ce823c7f76929406360e4595848a4bcb8b3a`, then
safely eject the card before board smoke.

Continuation deployment on 2026-07-02:

- Windows SD boot partition identified as `F:`, label `BOOT`, FAT32,
  removable, size `998367232` bytes.
- Previous SD `BOOT.BIN` was backed up to
  `F:\BOOT.BIN.bak_20260702_205558`.
- `BOOT_rx_dual_dma_axu4evp.BIN` was copied to `F:\BOOT.BIN`.
- SD `F:\BOOT.BIN` SHA-256 verified as
  `791134ef8f9317b52f9410f8a8e1ce823c7f76929406360e4595848a4bcb8b3a`.
- The Windows eject command was issued; the reader still showed `F:` as a
  zero-size removable slot afterward, consistent with the card media being
  ejected.

Board smoke on 2026-07-02:

- AXU4EVP booted the ALINX PetaLinux image and was reachable at
  `192.168.2.99` as root.
- SSH identity check returned hostname `petalinux` and Linux
  `5.4.0 #1 SMP Fri Aug 5 05:06:04 UTC 2022 aarch64 GNU/Linux`.
- `/root/rx_dual_dma_contract.h` SHA-256:
  `7af75b5a4fe764f9f01f186060709c1c503bdd5e49db8fbcc0fe5f9b67686399`.
- `/root/run_rx_dual_dma.py` SHA-256:
  `9d344c4bf7474c5ffce2a35c34ce8150c82b451dca16b62a3d9ef551865e12b6`.
- `python3 /root/run_rx_dual_dma.py --check-iomem --dry-status` passed:
  `/proc/iomem` reports `0x70000000..0x700fffff` does not overlap System RAM,
  DMA `S2MM_DMASR=0x00000001`, and RX counters read successfully with all
  packet/error counters at zero. No AXI register-read SError occurred.
- `dmesg | tail -n 80` after the dry-status run showed no SError/AXI abort.
  It did report `FAT-fs (mmcblk1p1): Volume was not properly unmounted`, so
  the SD FAT partition should be checked/cleanly unmounted later, but this did
  not block the register smoke.

## Prior PYNQ Loading Path

The previous two-board PYNQ-Z2 experiment used the PYNQ Overlay flow:

- RX Python calls `Overlay("spi_link_rx_pynq.bit", download=True)` by default.
- TX Python calls `Overlay("spi_link_tx_pynq.bit", download=True)` by default.
- Command-line runs were:
  - `python3 pynq_spi_rx_control.py --run-720x8`
  - `python3 pynq_spi_tx_control.py --run-720x8`
- Passing `--no-download` skips reloading the bitstream.

The AXU4EVP flow is different: it uses ALINX PetaLinux plus BOOT.BIN
replacement, then a `/dev/mem` Python helper for registers and DMA.

## Conclusion

Vivado implementation evidence is good enough for timing/DRC confidence:
timing is clean with useful margin, routing is complete, and DRC has no errors.

However, the full original pre-board verification plan is not complete because
phase sweep has a recorded local failure/incomplete status and Fujitsu RTL
regression was not rerun.

Conclusion: do not claim full pre-board verification complete yet. The PL0-only
AXU4EVP BOOT artifact is ready for controlled SD-card deployment, followed by a
board smoke that first runs `--check-iomem --dry-status` without TX connected.
