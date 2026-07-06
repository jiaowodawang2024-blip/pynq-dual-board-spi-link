#!/usr/bin/env python3
"""Create a clean AXU4EVP rootfs image for RX dual-DMA board smoke.

The ALINX rootfs tarball is extracted as an ordinary user, then the generated
ext4 image metadata is corrected from the tar headers with debugfs. This avoids
requiring sudo/fakeroot while preserving root-owned files in the image.
"""

import argparse
import hashlib
import os
from pathlib import Path
import shutil
import stat
import subprocess
import tarfile


REPO_ROOT = Path(__file__).resolve().parents[2]
DEFAULT_ROOTFS_CANDIDATES = (
    Path("/mnt/e/Xilinx_old/file/课程- course_s3 (4ev-p)/course_s3/8_sd_rootfs/board_system/SD/rootfs.tar.gz"),
    Path("/mnt/e/Xilinx/file/课程- course_s3 (4ev-p)/course_s3/8_sd_rootfs/board_system/SD/rootfs.tar.gz"),
)
DEFAULT_OUT = Path("/tmp/axu4evp_rx_rootfs.ext4")
DEFAULT_WORK = Path("/tmp/axu4evp_rx_rootfs_dir")
IMAGE_SIZE = "4G"


INTERFACES = """# /etc/network/interfaces -- configuration file for ifup(8), ifdown(8)

auto lo
iface lo inet loopback

auto eth0
iface eth0 inet static
    address 192.168.2.99
    netmask 255.255.255.0
    network 192.168.2.0

iface eth1 inet dhcp
iface wlan0 inet dhcp
iface atml0 inet dhcp

iface usb0 inet static
    address 192.168.7.2
    netmask 255.255.255.0
    network 192.168.7.0
    gateway 192.168.7.1

iface bnep0 inet dhcp
"""


NOTES = """AXU4EVP RX dual-DMA rootfs

This rootfs was rebuilt from the ALINX 8_sd_rootfs tarball for RX dual-DMA
board smoke. It intentionally disables the ALINX FAT-partition autostart hook
so stale autostart.sh/devmem scripts cannot touch old PL addresses.

Expected PL AXI-Lite addresses:
  AXI DMA S2MM control: 0x80000000
  RX control:           0x80010000

Do not use old PRBS/manual devmem commands against unknown 0x800xxxxx
addresses with this bitstream.
"""


def run(cmd, **kwargs):
    print("+ " + " ".join(str(item) for item in cmd), flush=True)
    return subprocess.run(cmd, check=True, **kwargs)


def find_default_rootfs():
    for path in DEFAULT_ROOTFS_CANDIDATES:
        if path.exists():
            return path
    raise FileNotFoundError("No default ALINX rootfs.tar.gz found")


def clean_path(path):
    if path.is_dir() and not path.is_symlink():
        shutil.rmtree(path)
    elif path.exists():
        path.unlink()


def copy_rx_helpers(root_dir):
    src_dir = REPO_ROOT / "linux"
    dst_dir = root_dir / "root"
    dst_dir.mkdir(parents=True, exist_ok=True)
    shutil.copy2(src_dir / "run_rx_dual_dma.py", dst_dir / "run_rx_dual_dma.py")
    shutil.copy2(src_dir / "rx_dual_dma_contract.h", dst_dir / "rx_dual_dma_contract.h")
    (dst_dir / "AXU4EVP_RX_NOTES.txt").write_text(NOTES, encoding="ascii")
    os.chmod(dst_dir / "run_rx_dual_dma.py", 0o755)
    os.chmod(dst_dir / "rx_dual_dma_contract.h", 0o644)
    os.chmod(dst_dir / "AXU4EVP_RX_NOTES.txt", 0o644)


def customize_rootfs(root_dir):
    interfaces = root_dir / "etc" / "network" / "interfaces"
    interfaces.write_text(INTERFACES, encoding="ascii")
    os.chmod(interfaces, 0o644)

    # The stock ALINX rootfs runs /media/sd-mmcblk*p1/autostart.sh from rc5.
    # Disable it for RX experiments so stale FAT scripts cannot devmem old PL.
    autostart_link = root_dir / "etc" / "rc5.d" / "S99autostart"
    if autostart_link.exists() or autostart_link.is_symlink():
        autostart_link.unlink()

    copy_rx_helpers(root_dir)


def tar_path(member):
    name = member.name
    if name == ".":
        return "/"
    if name.startswith("./"):
        name = name[2:]
    return "/" + name


def file_type_bits(member):
    if member.isdir():
        return stat.S_IFDIR
    if member.issym():
        return stat.S_IFLNK
    if member.isreg() or member.islnk():
        return stat.S_IFREG
    if member.ischr():
        return stat.S_IFCHR
    if member.isblk():
        return stat.S_IFBLK
    if member.isfifo():
        return stat.S_IFIFO
    return None


def debugfs_set(commands, path, uid, gid, mode):
    commands.append(f"set_inode_field {path} uid {uid}")
    commands.append(f"set_inode_field {path} gid {gid}")
    if mode is not None:
        commands.append(f"set_inode_field {path} mode 0{mode:o}")


def build_metadata_commands(rootfs_tar, commands_path):
    commands = []
    skip_paths = {"/etc/rc5.d/S99autostart"}
    override_paths = {
        "/etc/network/interfaces": (0, 0, stat.S_IFREG | 0o644),
        "/root/run_rx_dual_dma.py": (0, 0, stat.S_IFREG | 0o755),
        "/root/rx_dual_dma_contract.h": (0, 0, stat.S_IFREG | 0o644),
        "/root/AXU4EVP_RX_NOTES.txt": (0, 0, stat.S_IFREG | 0o644),
    }

    with tarfile.open(rootfs_tar, "r:gz") as tar:
        for member in tar:
            path = tar_path(member)
            if path in skip_paths or path == "/":
                continue
            type_bits = file_type_bits(member)
            if type_bits is None:
                continue
            mode = type_bits | (member.mode & 0o7777)
            debugfs_set(commands, path, member.uid, member.gid, mode)

    for path, (uid, gid, mode) in override_paths.items():
        debugfs_set(commands, path, uid, gid, mode)

    commands_path.write_text("\n".join(commands) + "\n", encoding="utf-8")


def sha256(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--rootfs-tar", type=Path, default=None)
    parser.add_argument("--out", type=Path, default=DEFAULT_OUT)
    parser.add_argument("--work-dir", type=Path, default=DEFAULT_WORK)
    parser.add_argument("--keep-work", action="store_true")
    args = parser.parse_args()

    rootfs_tar = args.rootfs_tar or find_default_rootfs()
    if not rootfs_tar.exists():
        raise SystemExit(f"rootfs tar not found: {rootfs_tar}")

    clean_path(args.work_dir)
    clean_path(args.out)
    args.work_dir.mkdir(parents=True)

    run(["tar", "--numeric-owner", "-xpf", str(rootfs_tar), "-C", str(args.work_dir)])
    customize_rootfs(args.work_dir)

    run(["truncate", "-s", IMAGE_SIZE, str(args.out)])
    run(["mkfs.ext4", "-F", "-L", "rootfs", "-d", str(args.work_dir), str(args.out)])

    debugfs_cmds = args.out.with_suffix(".debugfs.cmds")
    build_metadata_commands(rootfs_tar, debugfs_cmds)
    debugfs_log = args.out.with_suffix(".debugfs.log")
    print("+ debugfs -w -f " + str(debugfs_cmds) + " " + str(args.out) + f" > {debugfs_log}", flush=True)
    with open(debugfs_log, "w", encoding="utf-8", errors="replace") as log:
        subprocess.run(["debugfs", "-w", "-f", str(debugfs_cmds), str(args.out)],
                       check=True, stdout=log, stderr=subprocess.STDOUT)

    e2fsck = subprocess.run(["e2fsck", "-fy", str(args.out)], check=False)
    if e2fsck.returncode not in (0, 1):
        raise SystemExit(f"e2fsck failed with status {e2fsck.returncode}")

    print(f"ROOTFS_IMAGE={args.out}")
    print(f"ROOTFS_SHA256={sha256(args.out)}")
    print(f"DEBUGFS_CMDS={debugfs_cmds}")
    print(f"DEBUGFS_LOG={debugfs_log}")
    if not args.keep_work:
        clean_path(args.work_dir)


if __name__ == "__main__":
    main()
