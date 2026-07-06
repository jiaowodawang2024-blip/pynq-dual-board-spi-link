# PYNQ / AXU4EVP Three-Board SPI Link

This repository captures the current three-board SPI experiment:

- two PYNQ-Z2 boards run the same TX overlay and Python controller;
- one ALINX AXU4EVP board runs a dual-lane RX DMA design under PetaLinux;
- each TX board sends `720 * 4` packets with a 90-byte payload;
- TX uses a 200 MHz core clock, `spi_clock_div=1`, and 50 MHz SPI SCLK.

The intended application-level pass condition is the AXU4EVP RX report showing
`Result : PASS`, with DDR software checks passing for both lanes. The RX RTL
hardware payload checker counter is reported separately because it currently
uses an older payload-pattern expectation.

## Layout

- `rtl/`: canonical synthesizable SPI TX/RX and AXI/DMA RTL.
- `sim/` and `mk_sim/`: self-checking simulation wrappers and generated
  simulation projects.
- `vivado/`: project creation, build, constraints, and BOOT.BIN packaging Tcl.
- `pynq/`: TX PYNQ Python/Jupyter control scripts and the TX Linux run package.
- `linux/`: AXU4EVP RX Linux control script, register contract, and high-priority
  run wrapper.
- `tools/axu4evp_sd/`: rootfs/image.ub/SD-card preparation helpers.
- `artifacts/`: checked-in bitstreams, HWH/LTX files, BOOT.BIN inputs, reports,
  and checksums for fast reproduction.
- `docs/`: protocol notes, module history, and experiment reproduction notes.

## Fast Reproduction

Read [docs/reproduce_three_board_720x4.md](docs/reproduce_three_board_720x4.md)
for the minimum end-to-end flow. The short version is:

```sh
sha256sum -c artifacts/SHA256SUMS
```

Build or reuse artifacts:

```sh
vivado -mode batch -source vivado/scripts/build_tx.tcl
vivado -mode batch -source vivado/scripts/build_rx_dual_dma_axu4evp.tcl
vivado -mode batch -source vivado/scripts/package_rx_dual_dma_axu4evp_boot.tcl
```

Prepare AXU4EVP rootfs if rebuilding the SD card:

```sh
python3 tools/axu4evp_sd/create_axu4evp_rx_rootfs_image.py \
  --rootfs-tar <ALINX_8_sd_rootfs/rootfs.tar.gz> \
  --out /tmp/axu4evp_rx_rootfs.ext4
```

Collect board-side run packages:

```sh
tools/create_run_packages.sh
```

Run RX first, then both TX boards:

```sh
# AXU4EVP PetaLinux
cd /root/rx_dual_dma_run_720x4
./run_rx_720x4_high_priority.sh

# each PYNQ TX board
cd /home/xilinx/pynq
./run_tx_720x4_high_priority.sh
```

## Current Artifacts

The repository intentionally includes small binary artifacts needed to reproduce
the current lab state quickly:

- TX PYNQ: `artifacts/tx/spi_link_tx_pynq.bit/.hwh/.ltx`
- legacy PYNQ RX: `artifacts/rx/spi_link_rx_pynq.bit/.hwh/.ltx`
- AXU4EVP RX: `artifacts/rx/axu4evp/spi_link_rx_dual_dma_axu4evp.bit/.hwh`
- AXU4EVP boot files: `artifacts/rx/axu4evp/boot/`

Generated Vivado project directories, simulation waves, and full rootfs/SD
images are not tracked. Regenerate them from the checked-in scripts.

## Notes

- Vivado 2020.1 is used for the PYNQ-Z2 and AXU4EVP builds.
- AXU4EVP uses the ALINX PetaLinux SD image and boots PL from BOOT.BIN, not
  from a PYNQ overlay loader.
- The RX DDR capture buffer is reserved at physical `0x70000000`, size
  `0x00100000`.
- The RX AXI DMA S2MM control base is `0x80000000`; RX control base is
  `0x80010000`.
