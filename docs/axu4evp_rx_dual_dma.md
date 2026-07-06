# AXU4EVP Dual-SPI RX DMA Bring-Up

This path builds the dual-SPI RX DMA design for the ALINX AXU4EVP board. It is
for the three-board experiment where two PYNQ-Z2 TX boards drive one AXU4EVP RX
board.

## Clock Relation

- The two TX boards use their own PYNQ PL clocks and generate independent SPI
  SCK signals.
- RX lane0 and lane1 SCK/CS/MOSI inputs are asynchronous to the AXU4EVP PL
  clock and to each other.
- AXU4EVP RX SPI/core logic, AXI-Lite control, AXI DMA S2MM, and PS
  `S_AXI_HPC0_FPD` all use `pl_clk0`, requested at 200.0 MHz. Vivado 2020.1
  propagates this ZynqMP PS clock as `199998001` Hz.
- The AXU4EVP BOOT flow reuses the known-good PRBS demo FSBL/PMUFW/BL31/U-Boot
  chain. That chain is known to initialize `pl_clk0`; the RX design therefore
  avoids a custom `pl_clk1` dependency so Linux `/dev/mem` register reads do not
  hit an unclocked PS-to-PL path.
- `axis_cc` remains in the BD for structural parity with the PYNQ dual-DMA
  design, but in this AXU4EVP BOOT-compatible flow both sides are clocked by
  `pl_clk0`.

## FMC Wiring

The TX boards keep the current single-lane TX XDC pinout. The RX FMC adapter is
expected to be wired as follows:

| RX lane | FMC pin | Signal | FMC LA |
| --- | --- | --- | --- |
| lane0 | J2-38 | GND | GND |
| lane0 | J2-36 | MOSI | LA20_P |
| lane0 | J2-34 | CS_N | LA19_P |
| lane0 | J2-32 | SCK | LA32_P |
| lane0 | J2-30 | MISO | LA33_P |
| lane1 | J3-38 | GND | GND |
| lane1 | J3-36 | MOSI | LA01_P |
| lane1 | J3-34 | CS_N | LA06_P |
| lane1 | J3-32 | SCK | LA05_P |
| lane1 | J3-30 | MISO | LA10_P |

The checked-in pin map uses the AXU4EVB schematic and a Vivado 2020.1
`xczu4ev-sfvc784-1-i` package-pin query:

| FMC LA | AXU4EVP signal | PACKAGE_PIN |
| --- | --- | --- |
| LA20_P | B66_L2_P | E1 |
| LA19_P | B66_L3_P | F2 |
| LA32_P | B65_L24_P | H9 |
| LA33_P | B66_L8_P | A2 |
| LA01_P | B65_L13_P | L7 |
| LA06_P | B65_L22_P | K8 |
| LA05_P | B65_L20_P | J6 |
| LA10_P | B65_L6_P | R6 |

The pin map sets `LVCMOS18`, matching the AXU4EVP FMC/VCCO context in the
schematic.

## Vivado Build

Use Vivado 2020.1 with Zynq UltraScale+ EV device support. From the SPI-link
repo:

```sh
vivado -mode batch -source vivado/scripts/build_rx_dual_dma_axu4evp.tcl
```

Outputs:

- `artifacts/rx/axu4evp/spi_link_rx_dual_dma_axu4evp.bit`
- `artifacts/rx/axu4evp/spi_link_rx_dual_dma_axu4evp.hwh`
- `build/reports/rx_dual_dma_axu4evp/`
- checked-in report copies under `artifacts/rx/axu4evp/reports/`

The AXU4EVP address map is:

- AXI DMA S2MM control: `0x80000000`
- Dual-SPI RX control: `0x80010000`
- Reserved DDR capture buffer: `0x70000000`, size `0x00100000`

## BOOT.BIN Packaging

The ALINX PetaLinux SD image boots PL from `BOOT.BIN`; this is not a PYNQ
Overlay flow. The repository includes the known-good FSBL/PMUFW/BL31/U-Boot
components under `artifacts/rx/axu4evp/boot/components/`, so the default BOOT
packaging path does not depend on an external demo directory:

```sh
vivado -mode batch -source vivado/scripts/package_rx_dual_dma_axu4evp_boot.tcl
```

The script writes:

- `artifacts/rx/axu4evp/boot/BOOT_rx_dual_dma_axu4evp.BIN`
- `artifacts/rx/axu4evp/boot/rx_dual_dma_axu4evp.bif`

When run from Windows Vivado through WSL, the script stages BOOT inputs under
`E:/Xilinx/rx_dual_dma_axu4evp_boot` because bootgen cannot parse WSL UNC paths
inside a BIF. Override this with `AXU4EVP_BOOT_STAGE_DIR` if needed.
Override `AXU4EVP_BOOT_WORK_DIR` only when replacing the checked-in boot
components.

It does not copy to the SD card and does not program hardware.

Board-side install, using the current AXU4EVP PetaLinux SSH target:

```sh
scp -o HostKeyAlgorithms=+ssh-rsa \
    artifacts/rx/axu4evp/boot/BOOT_rx_dual_dma_axu4evp.BIN \
    root@192.168.2.99:/tmp/
ssh -o HostKeyAlgorithms=+ssh-rsa root@192.168.2.99
```

Then on the board:

```sh
mount /dev/mmcblk1p1 /media/sd-mmcblk1p1
cp /tmp/BOOT_rx_dual_dma_axu4evp.BIN /media/sd-mmcblk1p1/BOOT.BIN
sync
reboot
```

## Linux Smoke

Copy the Linux helper directory to the AXU4EVP rootfs, then run as root:

```sh
scp -o HostKeyAlgorithms=+ssh-rsa \
    linux/rx_dual_dma_contract.h \
    linux/run_rx_dual_dma.py \
    linux/run_rx_720x4_high_priority.sh \
    root@192.168.2.99:/root/
ssh -o HostKeyAlgorithms=+ssh-rsa root@192.168.2.99
cd /root
python3 run_rx_dual_dma.py --check-iomem --dry-status
sh run_rx_720x4_high_priority.sh
```

For one-lane bring-up:

```sh
python3 run_rx_dual_dma.py --check-iomem --lanes 0 --rounds 720 --frames-per-round 4 --payload-len 90
python3 run_rx_dual_dma.py --check-iomem --lanes 1 --rounds 720 --frames-per-round 4 --payload-len 90
```

The script prints an application report with DDR software checks, DMA/RX
counters, per-lane packet ranges, and hardware checker warnings. DDR software
payload validation is reported separately from the older hardware payload
checker counter.
