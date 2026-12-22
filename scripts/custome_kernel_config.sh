#!/bin/bash
set -euo pipefail

# Executed with CWD = project/ (RK3576 BSP workspace, after ./build.sh uboot)
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

if [ ! -f .current_config.mk ]; then
  echo "ERROR: .current_config.mk not found in $(pwd)"
  exit 1
fi

# Ensure FriendlyARM cross-compiler is in PATH for pre-flight olddefconfig check
if [ -d /opt/FriendlyARM/toolchain/11.3-aarch64/bin ]; then
  export PATH="/opt/FriendlyARM/toolchain/11.3-aarch64/bin:${PATH}"
fi

# 1. Create dedicated RK3576 Low-Latency Kconfig fragment
FRAGMENT_NAME="r76s_audio_ll.config"
FRAGMENT_PATH="kernel/arch/arm64/configs/${FRAGMENT_NAME}"

cat > "${FRAGMENT_PATH}" <<'EOF'
# NanoPi R76S Audio Low-Latency Kernel Fragment (Linux 6.1.141 / RK3576)

# Full low-latency preemption (no NONE, no VOLUNTARY, no DYNAMIC)
# CONFIG_PREEMPT_NONE is not set
# CONFIG_PREEMPT_VOLUNTARY is not set
CONFIG_PREEMPT=y
# CONFIG_PREEMPT_DYNAMIC is not set

# 1000 Hz tick rate with idle tickless (preserves CPU deep sleep)
CONFIG_NO_HZ_COMMON=y
# CONFIG_HZ_PERIODIC is not set
CONFIG_NO_HZ_IDLE=y
# CONFIG_NO_HZ_FULL is not set
CONFIG_NO_HZ=y
# CONFIG_HZ_100 is not set
# CONFIG_HZ_250 is not set
# CONFIG_HZ_300 is not set
CONFIG_HZ_1000=y
CONFIG_HZ=1000

# Explicitly preserve conservative CPUFreq governor and Rockchip thermal protection
CONFIG_CPU_FREQ=y
CONFIG_CPU_FREQ_GOV_CONSERVATIVE=y
CONFIG_CPU_FREQ_DEFAULT_GOV_CONSERVATIVE=y
CONFIG_THERMAL=y
CONFIG_CPU_THERMAL=y
CONFIG_DEVFREQ_THERMAL=y
CONFIG_ROCKCHIP_THERMAL=y
EOF

# 2. Append fragment to TARGET_KERNEL_CONFIG in .current_config.mk so it applies LAST
#    (after nanopi5_linux_defconfig, friendlywrt.config, and kvm.config)
source .current_config.mk
if ! echo " ${TARGET_KERNEL_CONFIG} " | grep -q " ${FRAGMENT_NAME} "; then
  NEW_KCFG="${TARGET_KERNEL_CONFIG} ${FRAGMENT_NAME}"
  echo "TARGET_KERNEL_CONFIG=\"${NEW_KCFG}\"" >> .current_config.mk
  TARGET_KERNEL_CONFIG="${NEW_KCFG}"
fi
echo "[INFO] Final TARGET_KERNEL_CONFIG = ${TARGET_KERNEL_CONFIG}"

# 3. Patch NanoPi R76S DTS (rk3576-nanopi5-rev02.dts)
bash "${SCRIPT_DIR}/patch_r76s_dts.sh"

# 4. Guard the unconditional rtw88 Wi-Fi driver block in sd-fuse/build-kernel.sh
#    with BUILD_THIRD_PARTY_DRIVER so BUILD_THIRD_PARTY_DRIVER=0 skips ALL extra Wi-Fi drivers
#    while keeping r8125, cryptodev-linux, and nft-fullcone intact.
BUILD_KERNEL_SH="scripts/sd-fuse/build-kernel.sh"
if [ ! -f "${BUILD_KERNEL_SH}" ]; then
  echo "ERROR: ${BUILD_KERNEL_SH} not found."
  exit 1
fi

python3 - "${BUILD_KERNEL_SH}" <<'PYEOF'
import pathlib, sys

path = pathlib.Path(sys.argv[1])
text = path.read_text()
marker = "# build rtw_8822ce wifi driver"
guard_tag = "# [r76s-audio-ll] guarded rtw88"

if guard_tag in text:
    print("[INFO] build-kernel.sh rtw88 guard already applied.")
    sys.exit(0)

if marker not in text:
    print("[WARN] rtw88 marker not found in build-kernel.sh; skipping guard.")
    sys.exit(0)

lines = text.splitlines(keepends=True)
start_idx = None
for i, line in enumerate(lines):
    if marker in line:
        start_idx = i
        break

# Find the opening "(cd ${OUT} && {" line and match its nesting depth to its closing "})"
open_idx = None
for j in range(start_idx + 1, len(lines)):
    if lines[j].strip().startswith("(cd ") and "{" in lines[j]:
        open_idx = j
        break

if open_idx is None:
    print("ERROR: failed to locate start of rtw88 subshell block in build-kernel.sh", file=sys.stderr)
    sys.exit(1)

depth = 0
end_idx = None
for j in range(open_idx, len(lines)):
    s = lines[j].strip()
    if s.startswith("(cd ") and s.endswith("{"):
        depth += 1
    elif s == "})":
        depth -= 1
        if depth == 0:
            end_idx = j
            break

if end_idx is None:
    print("ERROR: failed to locate closing '})' of rtw88 block in build-kernel.sh", file=sys.stderr)
    sys.exit(1)

indent = "    "
new_lines = (
    lines[:start_idx]
    + [f"{indent}{guard_tag}\n", f"{indent}if [ ${{BUILD_THIRD_PARTY_DRIVER}} -eq 1 ]; then\n"]
    + lines[start_idx:end_idx + 1]
    + [f"{indent}fi\n"]
    + lines[end_idx + 1:]
)
path.write_text("".join(new_lines))
print("[OK] Guarded rtw88 Wi-Fi driver block with BUILD_THIRD_PARTY_DRIVER in build-kernel.sh.")
PYEOF

bash -n "${BUILD_KERNEL_SH}"

# 5. Pre-flight kernel Kconfig resolution (defconfig + fragment + scripts/config + olddefconfig + verify)
echo "[INFO] Running pre-flight kernel Kconfig check..."
pushd kernel > /dev/null
  make CROSS_COMPILE=aarch64-linux-gnu- ARCH=arm64 distclean
  # shellcheck disable=SC2086
  make CROSS_COMPILE=aarch64-linux-gnu- ARCH=arm64 ${TARGET_KERNEL_CONFIG}

  # Also verify with scripts/config + olddefconfig that resolved config is stable
  ./scripts/config \
    --disable PREEMPT_NONE \
    --disable PREEMPT_VOLUNTARY \
    --enable PREEMPT \
    --disable PREEMPT_DYNAMIC \
    --disable HZ_PERIODIC \
    --enable NO_HZ_IDLE \
    --disable NO_HZ_FULL \
    --disable HZ_100 \
    --disable HZ_250 \
    --disable HZ_300 \
    --enable HZ_1000 \
    --set-val HZ 1000 \
    --enable CPU_FREQ_GOV_CONSERVATIVE \
    --enable CPU_FREQ_DEFAULT_GOV_CONSERVATIVE

  make CROSS_COMPILE=aarch64-linux-gnu- ARCH=arm64 olddefconfig

  # Ensure fragment-only path (which build-kernel.sh runs after distclean) produces identical critical values
  cp .config .config.preflight_scripts
  make CROSS_COMPILE=aarch64-linux-gnu- ARCH=arm64 distclean
  # shellcheck disable=SC2086
  make CROSS_COMPILE=aarch64-linux-gnu- ARCH=arm64 ${TARGET_KERNEL_CONFIG}
  make CROSS_COMPILE=aarch64-linux-gnu- ARCH=arm64 olddefconfig

  for sym in \
    CONFIG_PREEMPT \
    CONFIG_PREEMPT_NONE \
    CONFIG_PREEMPT_VOLUNTARY \
    CONFIG_PREEMPT_DYNAMIC \
    CONFIG_NO_HZ_IDLE \
    CONFIG_NO_HZ_FULL \
    CONFIG_HZ_100 \
    CONFIG_HZ_300 \
    CONFIG_HZ_1000 \
    CONFIG_HZ \
    CONFIG_CPU_FREQ_GOV_CONSERVATIVE \
    CONFIG_CPU_FREQ_DEFAULT_GOV_CONSERVATIVE \
    CONFIG_THERMAL \
    CONFIG_CPU_THERMAL \
    CONFIG_ROCKCHIP_THERMAL \
    CONFIG_NF_TABLES; do
    a=$(grep -E "^(# )?${sym}(=| is not set)" .config.preflight_scripts || echo "<unset>")
    b=$(grep -E "^(# )?${sym}(=| is not set)" .config || echo "<unset>")
    if [ "${a}" != "${b}" ]; then
      echo "ERROR: Kconfig mismatch for ${sym}: scripts/config='${a}' vs fragment='${b}'"
      exit 1
    fi
  done
  rm -f .config.preflight_scripts
popd > /dev/null

# Run strict verification on the pre-flight kernel/.config
bash "${SCRIPT_DIR}/verify_kernel_build.sh" --config-only

echo "[OK] Pre-flight kernel configuration, DTS patch, and Wi-Fi skip setup complete."
