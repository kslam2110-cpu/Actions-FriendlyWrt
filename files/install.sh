#!/bin/bash
set -euo pipefail

ROOTFS_DIR="${1:?Usage: install.sh <rootfs-dir>}"

# 1. Preload verified A53 pure RPS packet-steering hook (mode 0755)
mkdir -p "${ROOTFS_DIR}/usr/libexec/platform"
install -m 0755 ./usr/libexec/platform/packet-steering.sh \
  "${ROOTFS_DIR}/usr/libexec/platform/packet-steering.sh"

# 2. Remove rknpu auto-load entry (rknpu is disabled in R76S DTS)
rm -f "${ROOTFS_DIR}/etc/modules.d/10-rknpu"

# 3. Verify r8125 auto-load entry remains intact
if [ ! -f "${ROOTFS_DIR}/etc/modules.d/10-r8125" ]; then
  echo "ERROR: ${ROOTFS_DIR}/etc/modules.d/10-r8125 not found!"
  exit 1
fi

echo "[OK] Installed R76S Audio Low-Latency rootfs overlay into ${ROOTFS_DIR}"
