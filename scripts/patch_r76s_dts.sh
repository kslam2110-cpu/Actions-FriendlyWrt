#!/bin/bash
set -euo pipefail

# Executed with CWD = project/ (RK3576 BSP workspace)
DTS_FILE="kernel/arch/arm64/boot/dts/rockchip/rk3576-nanopi5-rev02.dts"
COMMON_DTSI="kernel/arch/arm64/boot/dts/rockchip/rk3576-nanopi5-common.dtsi"
SOC_DTSI="kernel/arch/arm64/boot/dts/rockchip/rk3576.dtsi"
MARKER="/* === R76S-AUDIO-LL-DTS-OVERRIDE === */"

for f in "${DTS_FILE}" "${COMMON_DTSI}" "${SOC_DTSI}"; do
  if [ ! -f "${f}" ]; then
    echo "ERROR: Expected DTS file not found: ${f}"
    exit 1
  fi
done

# Sanity check: ensure rev02 DTS is indeed FriendlyElec NanoPi R76S
if ! grep -q 'compatible = "friendlyelec,nanopi-r76s"' "${DTS_FILE}"; then
  echo "ERROR: ${DTS_FILE} does not match compatible = \"friendlyelec,nanopi-r76s\"."
  exit 1
fi

# Verify every target label exists in upstream DTSI files before overriding
LABELS=(
  adc0_keys
  rknpu
  rknpu_mmu
  hdmi_sound
  sai6
  route_hdmi
  hdmi_in_vp0
  hdmi
  hdptxphy_hdmi
  vop
  vop_mmu
  display_subsystem
)

for lbl in "${LABELS[@]}"; do
  if ! grep -Eq "(^|[[:space:]])${lbl}:" "${COMMON_DTSI}" "${SOC_DTSI}"; then
    echo "ERROR: DTS label '${lbl}' not found in ${COMMON_DTSI} or ${SOC_DTSI}."
    exit 1
  fi
done

if grep -qF "${MARKER}" "${DTS_FILE}"; then
  echo "[INFO] R76S Audio Low-Latency DTS override already present in ${DTS_FILE}, skipping."
  exit 0
fi

cat >> "${DTS_FILE}" <<'EOF'

/* === R76S-AUDIO-LL-DTS-OVERRIDE === */
/*
 * NanoPi R76S headless Audio Low-Latency hardware trim:
 * - Disable adc0_keys (removes ~9.1 Hz 100ms SARADC key polling IRQ on CPU0;
 *   saradc itself stays enabled for simple_vin).
 * - Disable rknpu / rknpu_mmu (removes rknpu hrtimer & rknpu_power_off threads;
 *   vdd_npu_s0 regulator is untouched for rockchip_suspend compatibility).
 * - Disable headless HDMI / CEC / VOP / display_subsystem pipeline as a closed
 *   dependency group (no external power/clock/PCIe/Ethernet/MMC/thermal impact).
 */

&adc0_keys {
	status = "disabled";
};

&rknpu {
	status = "disabled";
};

&rknpu_mmu {
	status = "disabled";
};

&hdmi_sound {
	status = "disabled";
};

&sai6 {
	status = "disabled";
};

&route_hdmi {
	status = "disabled";
};

&hdmi_in_vp0 {
	status = "disabled";
};

&hdmi {
	status = "disabled";
};

&hdptxphy_hdmi {
	status = "disabled";
};

&vop {
	status = "disabled";
};

&vop_mmu {
	status = "disabled";
};

&display_subsystem {
	status = "disabled";
};
EOF

echo "[OK] Patched ${DTS_FILE} with NanoPi R76S headless Audio Low-Latency overrides."
