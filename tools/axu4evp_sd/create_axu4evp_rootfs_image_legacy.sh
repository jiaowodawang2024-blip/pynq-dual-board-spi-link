#!/bin/sh
set -eu

ROOTFS_TAR='/mnt/e/Xilinx/file/课程- course_s3 (4ev-p)/course_s3/8_sd_rootfs/board_system/SD/rootfs.tar.gz'
ROOT_DIR=/tmp/axu4evp_rootfs_dir
IMAGE=/tmp/axu4evp_rootfs.ext4

rm -rf "$ROOT_DIR" "$IMAGE"
mkdir -p "$ROOT_DIR"
tar --numeric-owner -xpf "$ROOTFS_TAR" -C "$ROOT_DIR"
truncate -s 4G "$IMAGE"
mkfs.ext4 -F -L rootfs -d "$ROOT_DIR" "$IMAGE"
e2fsck -fn "$IMAGE"
ls -lh "$IMAGE"
