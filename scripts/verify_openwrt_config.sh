#!/bin/bash
set -euo pipefail

DOT_CONFIG="${1:?Usage: verify_openwrt_config.sh <path-to-.config> [report-file]}"
REPORT_FILE="${2:-}"

if [ ! -f "${DOT_CONFIG}" ]; then
  echo "ERROR: OpenWrt .config not found: ${DOT_CONFIG}"
  exit 1
fi

FAIL=0
REPORT_LINES=()

require_y() {
  local sym="$1"
  if grep -q "^${sym}=y$" "${DOT_CONFIG}"; then
    REPORT_LINES+=("[OK]   ${sym}=y")
  else
    local actual
    actual=$(grep -E "^(# )?${sym}(=| is not set)" "${DOT_CONFIG}" | head -n 1 || echo "<missing>")
    REPORT_LINES+=("[FAIL] Expected ${sym}=y, got: ${actual}")
    FAIL=1
  fi
}

forbid_y() {
  local regex="$1"
  local label="$2"
  local matches
  matches=$(grep -E "^CONFIG_PACKAGE_(${regex})=y$" "${DOT_CONFIG}" || true)
  if [ -z "${matches}" ]; then
    REPORT_LINES+=("[OK]   Excluded from rootfs: ${label}")
  else
    REPORT_LINES+=("[FAIL] Unwanted package enabled (=y) for ${label}:")
    while IFS= read -r line; do
      REPORT_LINES+=("       ${line}")
    done <<< "${matches}"
    FAIL=1
  fi
}

# Required core wired routing & management packages
for sym in \
  CONFIG_PACKAGE_dropbear \
  CONFIG_PACKAGE_uhttpd \
  CONFIG_PACKAGE_luci \
  CONFIG_PACKAGE_dnsmasq-full \
  CONFIG_PACKAGE_firewall4 \
  CONFIG_PACKAGE_ethtool \
  CONFIG_PACKAGE_ip-full \
  CONFIG_PACKAGE_curl; do
  require_y "${sym}"
done

# Forbidden non-essential packages (must not be =y in rootfs)
forbid_y 'vsftpd(-tls)?' 'vsftpd'
forbid_y 'samba4-.*|luci-app-samba4' 'samba4'
forbid_y 'wsdd2' 'wsdd2'
forbid_y 'wpad.*|hostapd.*|wpa-supplicant.*|wifi-scripts|iw|brcmfmac-firmware.*|iwlwifi-firmware.*|rtl88.*-firmware|mt76.*-firmware|mt79.*-firmware' 'wpad/hostapd/wireless'
forbid_y 'kmod-brcmfmac|kmod-brcmutil|kmod-cfg80211' 'wireless kmods in rootfs'
forbid_y 'luci-app-statistics|collectd(-mod-.*)?' 'luci-app-statistics/collectd'
forbid_y 'luci-app-nlbwmon|nlbwmon' 'nlbwmon'
forbid_y 'luci-app-aria2|aria2(-openssl)?' 'aria2'
forbid_y 'luci-app-minidlna|minidlna' 'minidlna'
forbid_y 'luci-app-hd-idle|hd-idle' 'hd-idle'
forbid_y 'luci-app-upnp|miniupnpd(-nftables|-iptables)?' 'miniupnpd'
forbid_y 'odhcpd(-ipv6only)?' 'odhcpd'

printf '%s\n' "${REPORT_LINES[@]}"
if [ -n "${REPORT_FILE}" ]; then
  mkdir -p "$(dirname "${REPORT_FILE}")"
  printf '%s\n' "${REPORT_LINES[@]}" > "${REPORT_FILE}"
fi

if [ "${FAIL}" -ne 0 ]; then
  echo "ERROR: OpenWrt .config verification failed!"
  exit 1
fi

echo "[OK] OpenWrt .config verification passed."
