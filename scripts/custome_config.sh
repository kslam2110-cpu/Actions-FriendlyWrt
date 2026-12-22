#!/bin/bash
set -euo pipefail

# Executed with CWD = project/ (synced from friendlywrt_manifests master-v25.12 rk3576.xml)
CFG_DIR="configs/rockchip"
NANOPI_CFG="${CFG_DIR}/01-nanopi"
CUSTOM_CFG="${CFG_DIR}/03-custom"
WIFI_CFG="${CFG_DIR}/05-wifi"
OVERRIDE_CFG="${CFG_DIR}/99-r76s-audio-ll"

if [ ! -f "${NANOPI_CFG}" ]; then
  echo "ERROR: ${NANOPI_CFG} not found."
  exit 1
fi

# 1. Disable Toolchain / ImageBuilder / SDK to save CI time and disk space
sed -i -e '/CONFIG_MAKE_TOOLCHAIN=y/d' "${NANOPI_CFG}"
sed -i -e 's/CONFIG_IB=y/# CONFIG_IB is not set/g' "${NANOPI_CFG}"
sed -i -e 's/CONFIG_SDK=y/# CONFIG_SDK is not set/g' "${NANOPI_CFG}"

# 2. Remove Wi-Fi firmware config fragment and CFG80211 testmode
rm -f "${WIFI_CFG}"
if [ -f "${CUSTOM_CFG}" ]; then
  sed -i -e '/^CONFIG_PACKAGE_CFG80211_TESTMODE=/d' "${CUSTOM_CFG}"
fi

# 3. Strip unwanted packages and their sub-options from 01-nanopi
#    Note: mk-friendlywrt.sh appends CONFIG_ALL_KMODS=y, so removing =y on
#    wireless kmods keeps them out of rootfs (as =m) without breaking Kconfig.
STRIP_PATTERNS=(
  '^CONFIG_PACKAGE_vsftpd'
  '^CONFIG_PACKAGE_samba4'
  '^CONFIG_PACKAGE_luci-app-samba4'
  '^CONFIG_SAMBA4_SERVER_'
  '^CONFIG_PACKAGE_wsdd2'
  '^CONFIG_PACKAGE_wpad'
  '^CONFIG_PACKAGE_hostapd'
  '^CONFIG_PACKAGE_wpa-supplicant'
  '^CONFIG_PACKAGE_wpa-cli'
  '^CONFIG_WPA_MSG_MIN_PRIORITY'
  '^CONFIG_PACKAGE_wifi-scripts'
  '^CONFIG_PACKAGE_wireless-regdb'
  '^CONFIG_PACKAGE_iw='
  '^CONFIG_PACKAGE_brcmfmac-firmware'
  '^CONFIG_PACKAGE_kmod-brcmfmac'
  '^CONFIG_PACKAGE_kmod-brcmutil'
  '^CONFIG_PACKAGE_kmod-cfg80211'
  '^CONFIG_PACKAGE_luci-app-statistics'
  '^CONFIG_PACKAGE_collectd'
  '^CONFIG_PACKAGE_rrdtool1'
  '^CONFIG_PACKAGE_librrd1'
  '^CONFIG_PACKAGE_luci-app-nlbwmon'
  '^CONFIG_PACKAGE_nlbwmon'
  '^CONFIG_PACKAGE_luci-app-aria2'
  '^CONFIG_PACKAGE_aria2'
  '^CONFIG_ARIA2_'
  '^CONFIG_PACKAGE_luci-app-minidlna'
  '^CONFIG_PACKAGE_minidlna'
  '^CONFIG_PACKAGE_luci-app-hd-idle'
  '^CONFIG_PACKAGE_hd-idle'
  '^CONFIG_PACKAGE_luci-app-upnp'
  '^CONFIG_PACKAGE_miniupnpd'
  '^CONFIG_PACKAGE_odhcpd'
)

for pat in "${STRIP_PATTERNS[@]}"; do
  sed -i -E "/${pat}/d" "${NANOPI_CFG}"
done

# 4. Append explicit R76S Audio Low-Latency package overrides (applied last by mk-friendlywrt.sh)
cat > "${OVERRIDE_CFG}" <<'EOF'
# --- NanoPi R76S Minimal Audio Low-Latency Package Policy ---

# Explicitly retain core wired routing & management packages
CONFIG_PACKAGE_dropbear=y
CONFIG_PACKAGE_uhttpd=y
CONFIG_PACKAGE_uhttpd-mod-ubus=y
CONFIG_PACKAGE_luci=y
CONFIG_PACKAGE_luci-base=y
CONFIG_PACKAGE_luci-light=y
CONFIG_PACKAGE_luci-mod-admin-full=y
CONFIG_PACKAGE_luci-app-firewall=y
CONFIG_PACKAGE_luci-ssl-openssl=y
# CONFIG_PACKAGE_dnsmasq is not set
CONFIG_PACKAGE_dnsmasq-full=y
CONFIG_PACKAGE_firewall4=y
CONFIG_PACKAGE_ethtool=y
CONFIG_PACKAGE_ip-full=y
CONFIG_PACKAGE_curl=y

# Explicitly disable non-essential packages (including OpenWrt default packages)
# CONFIG_PACKAGE_vsftpd is not set
# CONFIG_PACKAGE_vsftpd-tls is not set
# CONFIG_PACKAGE_samba4-server is not set
# CONFIG_PACKAGE_samba4-libs is not set
# CONFIG_PACKAGE_luci-app-samba4 is not set
# CONFIG_PACKAGE_wsdd2 is not set
# CONFIG_PACKAGE_wpad is not set
# CONFIG_PACKAGE_wpad-basic is not set
# CONFIG_PACKAGE_wpad-basic-mbedtls is not set
# CONFIG_PACKAGE_wpad-basic-openssl is not set
# CONFIG_PACKAGE_wpad-basic-wolfssl is not set
# CONFIG_PACKAGE_wpad-openssl is not set
# CONFIG_PACKAGE_wpad-mbedtls is not set
# CONFIG_PACKAGE_wpad-mini is not set
# CONFIG_PACKAGE_wpad-mesh-openssl is not set
# CONFIG_PACKAGE_wpad-mesh-mbedtls is not set
# CONFIG_PACKAGE_hostapd is not set
# CONFIG_PACKAGE_hostapd-common is not set
# CONFIG_PACKAGE_hostapd-openssl is not set
# CONFIG_PACKAGE_hostapd-basic-openssl is not set
# CONFIG_PACKAGE_hostapd-basic-mbedtls is not set
# CONFIG_PACKAGE_hostapd-mini is not set
# CONFIG_PACKAGE_wpa-supplicant is not set
# CONFIG_PACKAGE_wpa-supplicant-openssl is not set
# CONFIG_PACKAGE_wpa-supplicant-mbedtls is not set
# CONFIG_PACKAGE_wpa-supplicant-mini is not set
# CONFIG_PACKAGE_wifi-scripts is not set
# CONFIG_PACKAGE_wireless-regdb is not set
# CONFIG_PACKAGE_iw is not set
# CONFIG_PACKAGE_brcmfmac-firmware-usb is not set
# CONFIG_PACKAGE_luci-app-statistics is not set
# CONFIG_PACKAGE_collectd is not set
# CONFIG_PACKAGE_rrdtool1 is not set
# CONFIG_PACKAGE_librrd1 is not set
# CONFIG_PACKAGE_luci-app-nlbwmon is not set
# CONFIG_PACKAGE_nlbwmon is not set
# CONFIG_PACKAGE_luci-app-aria2 is not set
# CONFIG_PACKAGE_aria2 is not set
# CONFIG_PACKAGE_aria2-openssl is not set
# CONFIG_PACKAGE_luci-app-minidlna is not set
# CONFIG_PACKAGE_minidlna is not set
# CONFIG_PACKAGE_luci-app-hd-idle is not set
# CONFIG_PACKAGE_hd-idle is not set
# CONFIG_PACKAGE_luci-app-upnp is not set
# CONFIG_PACKAGE_miniupnpd is not set
# CONFIG_PACKAGE_miniupnpd-nftables is not set
# CONFIG_PACKAGE_miniupnpd-iptables is not set
# CONFIG_PACKAGE_odhcpd is not set
# CONFIG_PACKAGE_odhcpd-ipv6only is not set
EOF

echo "[OK] Applied R76S OpenWrt package customizations to ${CFG_DIR}"
ls -la "${CFG_DIR}"
