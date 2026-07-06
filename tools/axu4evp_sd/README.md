# AXU4EVP SD Helpers

These scripts prepare the ALINX AXU4EVP PetaLinux SD card for the dual-lane RX
DMA experiment.

Main flow:

```sh
python3 tools/axu4evp_sd/create_axu4evp_rx_rootfs_image.py \
  --rootfs-tar <ALINX_8_sd_rootfs/rootfs.tar.gz> \
  --out /tmp/axu4evp_rx_rootfs.ext4
```

Then run from Windows PowerShell:

```powershell
Set-ExecutionPolicy -Scope Process Bypass
.\tools\axu4evp_sd\write_axu4evp_rx_sd.ps1 -DiskNumber <USB_SD_DISK_NUMBER> `
  -RootfsImage "\\wsl.localhost\Ubuntu-24.04\tmp\axu4evp_rx_rootfs.ext4"
```

`create_axu4evp_rx_rootfs_image.py` customizes the rootfs by:

- assigning static `eth0` IP `192.168.2.99`;
- disabling the stock ALINX FAT-partition autostart hook;
- installing `linux/run_rx_dual_dma.py` and `linux/rx_dual_dma_contract.h`
  under `/root`.

`write_axu4evp_rx_sd.ps1` copies the checked-in BOOT files from
`artifacts/rx/axu4evp/boot/` and writes the generated ext4 image to partition 2.

The `*_legacy.*` scripts are retained for history and should not be used for a
fresh reproduction unless you intentionally want the older hard-coded paths.
