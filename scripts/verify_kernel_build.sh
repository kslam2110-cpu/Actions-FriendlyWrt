#!/bin/bash
set -euo pipefail

# Usage:
#   verify_kernel_build.sh --config-only
#   verify_kernel_build.sh [report-file]
# Executed with CWD = project/

CONFIG_ONLY=0
REPORT_FILE=""
if [ "${1:-}" = "--config-only" ]; then
  CONFIG_ONLY=1
else
  REPORT_FILE="${1:-}"
fi

KCONFIG="kernel/.config"
if [ ! -f "${KCONFIG}" ]; then
  echo "ERROR: ${KCONFIG} not found."
  exit 1
fi

FAIL=0
REPORT_LINES=()

check_exact() {
  local expected="$1"
  if grep -qxF "${expected}" "${KCONFIG}"; then
    REPORT_LINES+=("[OK]   ${expected}")
  else
    local key
    key=$(echo "${expected}" | sed -E 's/^# //; s/(=.*| is not set)$//')
    local actual
    actual=$(grep -E "^(# )?${key}(=| is not set)" "${KCONFIG}" | head -n 1 || echo "<missing>")
    REPORT_LINES+=("[FAIL] Expected '${expected}', got '${actual}'")
    FAIL=1
  fi
}

check_not_enabled() {
  local sym="$1"
  if grep -Eq "^${sym}=(y|m)$" "${KCONFIG}"; then
    local actual
    actual=$(grep -E "^${sym}=" "${KCONFIG}" | head -n 1)
    REPORT_LINES+=("[FAIL] Expected ${sym} disabled, got '${actual}'")
    FAIL=1
  else
    local actual
    actual=$(grep -E "^# ${sym} is not set$" "${KCONFIG}" | head -n 1 || echo "<absent/disabled>")
    REPORT_LINES+=("[OK]   ${sym}: ${actual}")
  fi
}

check_enabled_ym() {
  local sym="$1"
  if grep -Eq "^${sym}=(y|m)$" "${KCONFIG}"; then
    local actual
    actual=$(grep -E "^${sym}=" "${KCONFIG}" | head -n 1)
    REPORT_LINES+=("[OK]   ${actual}")
  else
    local actual
    actual=$(grep -E "^(# )?${sym}(=| is not set)" "${KCONFIG}" | head -n 1 || echo "<missing>")
    REPORT_LINES+=("[FAIL] Expected ${sym}=y|m, got '${actual}'")
    FAIL=1
  fi
}

# 1. Preemption & Timer / Tickless
check_exact "CONFIG_PREEMPT=y"
check_not_enabled "CONFIG_PREEMPT_NONE"
check_not_enabled "CONFIG_PREEMPT_VOLUNTARY"
check_not_enabled "CONFIG_PREEMPT_DYNAMIC"
check_exact "CONFIG_HZ_1000=y"
check_exact "CONFIG_HZ=1000"
check_not_enabled "CONFIG_HZ_100"
check_not_enabled "CONFIG_HZ_250"
check_not_enabled "CONFIG_HZ_300"
check_exact "CONFIG_NO_HZ_IDLE=y"
check_not_enabled "CONFIG_NO_HZ_FULL"
check_not_enabled "CONFIG_HZ_PERIODIC"

# 2. CPUFreq conservative governor & Thermal protection
check_exact "CONFIG_CPU_FREQ=y"
check_exact "CONFIG_CPU_FREQ_GOV_CONSERVATIVE=y"
check_exact "CONFIG_CPU_FREQ_DEFAULT_GOV_CONSERVATIVE=y"
check_exact "CONFIG_THERMAL=y"
check_exact "CONFIG_CPU_THERMAL=y"
check_exact "CONFIG_DEVFREQ_THERMAL=y"
check_exact "CONFIG_ROCKCHIP_THERMAL=y"

# 3. Networking / nftables / fw4 / fq_codel
check_enabled_ym "CONFIG_NF_TABLES"
check_exact "CONFIG_NF_TABLES_INET=y"
check_enabled_ym "CONFIG_NFT_CT"
check_enabled_ym "CONFIG_NFT_MASQ"
check_enabled_ym "CONFIG_NFT_NAT"
check_enabled_ym "CONFIG_NFT_REJECT"
check_exact "CONFIG_NET_SCH_FQ_CODEL=y"

if [ "${CONFIG_ONLY}" -eq 0 ]; then
  # 4. Verify r8125 external driver was built and extra 3rd-party Wi-Fi modules were NOT built
  R8125_KO=$(find out/output_rk3576_kmodules/lib/modules -name 'r8125.ko' 2>/dev/null | head -n 1 || true)
  if [ -n "${R8125_KO}" ]; then
    REPORT_LINES+=("[OK]   r8125 driver present: ${R8125_KO}")
  else
    REPORT_LINES+=("[FAIL] r8125.ko not found under out/output_rk3576_kmodules/lib/modules!")
    FAIL=1
  fi

  EXTRA_WIFI=$(find out/output_rk3576_kmodules/lib/modules -maxdepth 3 \( \
    -name 'rtl8821CU.ko' -o -name 'rtl8822bu.ko' -o -name 'rtl8822cs.ko' -o \
    -name 'rtl8822ce.ko' -o -name 'rtl8812au.ko' -o -name 'rtl8851bu.ko' -o \
    -name 'rtw_8822ce.ko' -o -name 'rtw_core.ko' \
  \) 2>/dev/null || true)
  if [ -z "${EXTRA_WIFI}" ]; then
    REPORT_LINES+=("[OK]   Extra 3rd-party Wi-Fi drivers skipped cleanly")
  else
    REPORT_LINES+=("[FAIL] Unexpected 3rd-party Wi-Fi modules found: ${EXTRA_WIFI}")
    FAIL=1
  fi

  # 5. Verify compiled NanoPi R76S DTB disabled nodes via dtc
  R76S_DTB="kernel/arch/arm64/boot/dts/rockchip/rk3576-nanopi5-rev02.dtb"
  if [ ! -f "${R76S_DTB}" ]; then
    REPORT_LINES+=("[FAIL] Compiled DTB not found: ${R76S_DTB}")
    FAIL=1
  elif command -v dtc >/dev/null 2>&1; then
    DECOMPILED=$(mktemp)
    dtc -I dtb -O dts -q -o "${DECOMPILED}" "${R76S_DTB}"
    python3 - "${DECOMPILED}" <<'PYEOF' || FAIL=1
import pathlib, re, sys

text = pathlib.Path(sys.argv[1]).read_text()

# Parse simple top-level/named node status properties from decompiled DTS
targets = [
    "adc0-keys",
    "npu@27700000",
    "iommu@27702000",
    "hdmi-sound",
    "hdmi@27da0000",
    "hdmiphy@2b000000",
    "vop@27d00000",
    "iommu@27d07e00",
    "display-subsystem",
]

# Stack-based brace parser for DTS nodes
stack = []
node_props = {}
for raw_line in text.splitlines():
    line = raw_line.strip()
    if line.endswith("{"):
        node_name = line[:-1].strip().split()[-1]
        stack.append(node_name)
        node_props.setdefault(node_name, {})
    elif line == "};":
        if stack:
            stack.pop()
    elif "=" in line and stack:
        k, v = line.split("=", 1)
        node_props[stack[-1]][k.strip()] = v.strip().rstrip(";")

failed = False
for t in targets:
    props = node_props.get(t)
    if props is None:
        print(f"[FAIL] DTB node '{t}' not found in decompiled rk3576-nanopi5-rev02.dtb")
        failed = True
        continue
    status = props.get("status", "<implicit-okay>")
    if status == '"disabled"':
        print(f"[OK]   DTB node '{t}' status = {status}")
    else:
        print(f"[FAIL] DTB node '{t}' expected status = \"disabled\", got {status}")
        failed = True

if failed:
    sys.exit(1)
PYEOF
    if [ "${FAIL}" -eq 0 ]; then
      REPORT_LINES+=("[OK]   DTB verification passed for ${R76S_DTB} (adc0-keys, rknpu, HDMI/CEC/VOP all disabled)")
    else
      REPORT_LINES+=("[FAIL] DTB verification failed for ${R76S_DTB}")
    fi
    rm -f "${DECOMPILED}"
  else
    REPORT_LINES+=("[WARN] dtc not installed; skipped DTB decompilation check")
  fi
fi

printf '%s\n' "${REPORT_LINES[@]}"
if [ -n "${REPORT_FILE}" ]; then
  mkdir -p "$(dirname "${REPORT_FILE}")"
  printf '%s\n' "${REPORT_LINES[@]}" > "${REPORT_FILE}"
fi

if [ "${FAIL}" -ne 0 ]; then
  echo "ERROR: Kernel build verification failed!"
  exit 1
fi

echo "[OK] Kernel verification passed."
