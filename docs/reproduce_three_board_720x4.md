# Reproduce the Three-Board 720x4 Experiment

This is the minimum flow to reproduce the current lab setup on another PC.

## 1. Clone and Check Artifacts

```sh
git clone git@github.com:jiaowodawang2024-blip/pynq-dual-board-spi-link.git
cd pynq-dual-board-spi-link
sha256sum -c artifacts/SHA256SUMS
```

Required tools:

- Vivado 2020.1 with PYNQ-Z2 and `xczu4ev-sfvc784-1-i` support.
- Python 3 on the host, PYNQ Linux, and AXU4EVP PetaLinux.
- ALINX AXU4EVP `8_sd_rootfs` rootfs tarball if rebuilding the SD rootfs.

## 2. Build or Reuse Bitstreams

The checked-in artifacts can be used directly. To rebuild:

```sh
vivado -mode batch -source vivado/scripts/build_tx.tcl
vivado -mode batch -source vivado/scripts/build_rx_dual_dma_axu4evp.tcl
vivado -mode batch -source vivado/scripts/package_rx_dual_dma_axu4evp_boot.tcl
```

Important outputs:

- TX PYNQ overlay: `artifacts/tx/spi_link_tx_pynq.bit/.hwh/.ltx`
- AXU4EVP RX overlay metadata: `artifacts/rx/axu4evp/spi_link_rx_dual_dma_axu4evp.bit/.hwh`
- AXU4EVP boot image: `artifacts/rx/axu4evp/boot/BOOT_rx_dual_dma_axu4evp.BIN`

`package_rx_dual_dma_axu4evp_boot.tcl` uses the checked-in boot components from
`artifacts/rx/axu4evp/boot/components/` by default. Override
`AXU4EVP_BOOT_WORK_DIR` only when replacing FSBL/PMUFW/BL31/U-Boot.

## 3. Prepare the AXU4EVP SD Card

If only replacing PL, copy these files to the FAT boot partition:

- `artifacts/rx/axu4evp/boot/BOOT_rx_dual_dma_axu4evp.BIN` as `BOOT.BIN`
- `artifacts/rx/axu4evp/boot/image.ub`
- `artifacts/rx/axu4evp/boot/boot.scr`

If rebuilding the rootfs image:

```sh
python3 tools/axu4evp_sd/create_axu4evp_rx_rootfs_image.py \
  --rootfs-tar <ALINX_8_sd_rootfs/rootfs.tar.gz> \
  --out /tmp/axu4evp_rx_rootfs.ext4
```

From Windows PowerShell, write and verify the SD card:

```powershell
Set-ExecutionPolicy -Scope Process Bypass
.\tools\axu4evp_sd\write_axu4evp_rx_sd.ps1 -DiskNumber <USB_SD_DISK_NUMBER> `
  -RootfsImage "\\wsl.localhost\Ubuntu-24.04\tmp\axu4evp_rx_rootfs.ext4"
```

The PowerShell script checks that the selected disk is a 30-33 GB USB device
before writing.

## 4. Install Run Packages

Create board-side run packages:

```sh
tools/create_run_packages.sh
```

On each PYNQ TX board, copy `dist/tx_pynq_run_720x4/`. It contains:

```text
pynq_spi_tx_control.py
pynq_spi_tx_control.ipynb
pynq_spi_timing_tests.py
run_tx_720x4_high_priority.sh
spi_link_tx_pynq.bit
spi_link_tx_pynq.hwh
spi_link_tx_pynq.ltx
```

On AXU4EVP PetaLinux, copy `dist/rx_axu4evp_run_720x4/`. It contains:

```text
linux/run_rx_720x4_high_priority.sh
linux/run_rx_dual_dma.py
linux/rx_dual_dma_contract.h
artifacts/rx/axu4evp/spi_link_rx_dual_dma_axu4evp.bit
artifacts/rx/axu4evp/spi_link_rx_dual_dma_axu4evp.hwh
```

Example AXU4EVP target directory:

```sh
mkdir -p /root/rx_dual_dma_run_720x4
cd /root/rx_dual_dma_run_720x4
```

## 5. Wire and Run

Use the FMC wiring in [axu4evp_rx_dual_dma.md](axu4evp_rx_dual_dma.md). Start RX
first, then start both TX boards:

```sh
# AXU4EVP PetaLinux
./run_rx_720x4_high_priority.sh

# PYNQ TX board 0 and TX board 1
./run_tx_720x4_high_priority.sh
```

The TX wrapper runs:

```sh
python3 ./pynq_spi_tx_control.py --bitfile ./spi_link_tx_pynq.bit \
  --run-720x4 --rounds 720 --frames-per-round 4 --payload-len 90 \
  --spi-clock-div 1 --reset-before-run
```

The RX wrapper runs:

```sh
python3 ./run_rx_dual_dma.py --check-iomem --lanes 0,1 \
  --rounds 720 --frames-per-round 4 --payload-len 90
```

## 6. Expected Result

Expected RX application report:

```text
Result             : PASS
Run profile        : lanes=0,1 rounds=720 frames_per_round=4 payload_len=90B
DDR software check : PASS
DMA/RX counters    : PASS
RX dual summary: final_pass=True
```

If `Hardware checker` reports payload warnings while `DDR software check` is
`PASS`, treat the application data path as successful for this experiment. The
hardware payload checker counter is stricter/stale relative to the TX software
payload pattern used by the DDR parser.
