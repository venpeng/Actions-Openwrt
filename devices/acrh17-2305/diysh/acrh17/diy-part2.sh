#!/bin/bash
#
# https://github.com/P3TERX/Actions-OpenWrt
# File name: diy-part2.sh
# Description: OpenWrt DIY script part 2 (After Update feeds)
#
# Copyright (c) 2019-2024 P3TERX <https://p3terx.com>
#
# This is free software, licensed under the MIT License.
# See /LICENSE for more information.
#

# =============================================================
# feeds 覆盖：sing-box 1.11.15 -> 1.12.25，Go 1.21.13 -> 1.23.12
#
# 23.05 的 immortalwrt/packages 分支已经冻结：
#   - net/sing-box 停在 1.11.15
#   - lang/golang 停在 1.21.13，而 sing-box 1.12.25 的 go.mod 要求 go >= 1.23.1
# 两个包都从各自上游较新分支取改进版，放仓库 patches/feeds/ 下随构建走，
# 构建时不再联网拉第三方 feed：
#   - sing-box/Makefile  <- immortalwrt/packages@openwrt-24.10（1.12.25，
#     PKG_HASH 与官方 codeload tar.gz 的 sha256 一致）
#   - lang/golang/*      <- sbwml/packages_lang_golang@23.x（Go 1.23.12，
#     用预编译 bootstrap，适配 23.05 构建系统；整目录替换保证脚本自洽）
#
# 这一步必须在 feeds install 之后、make defconfig 之前跑：
#   package/feeds/packages/* 是符号链接，改 feeds/packages 下的文件即刻生效，
#   defconfig 重新扫包时才会读到新版本。
# =============================================================
DEVICE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
OVR_DIR="$DEVICE_DIR/patches/feeds/packages"

if [ -d "$OVR_DIR" ] && [ -d "./feeds/packages" ]; then
  mkdir -p ./feeds/packages/net/sing-box
  cp -f "$OVR_DIR/net/sing-box/Makefile" ./feeds/packages/net/sing-box/Makefile

  rm -rf ./feeds/packages/lang/golang
  cp -a "$OVR_DIR/lang/golang" ./feeds/packages/lang/golang
  chmod +x ./feeds/packages/lang/golang/golang-build.sh \
           ./feeds/packages/lang/golang/golang/files/go-gcc-helper

  SB_VER="$(sed -n 's/^PKG_VERSION:=//p' ./feeds/packages/net/sing-box/Makefile | head -1)"
  GO_MM="$(sed -n 's/^GO_VERSION_MAJOR_MINOR:=//p' ./feeds/packages/lang/golang/golang/Makefile | head -1)"
  GO_PT="$(sed -n 's/^GO_VERSION_PATCH:=//p' ./feeds/packages/lang/golang/golang/Makefile | head -1)"
  if [ "$SB_VER" != "1.12.25" ]; then
    echo "::error::sing-box 覆盖失败：期望 1.12.25，实际 ${SB_VER:-空}"
    exit 1
  fi
  echo "✅ feeds 覆盖就绪: sing-box ${SB_VER} / Go ${GO_MM}.${GO_PT}"
else
  echo "::warning::未找到 $OVR_DIR 或 feeds/packages，跳过 sing-box/Go 升级（将编 23.05 自带的 1.11.15）"
fi

# LAN 网关 / 主机名 / 主题保持上游默认（192.168.1.1），不再按网段替换。

# 改 WiFi 默认 SSID
WRT_WIFI="ASUS"
SSID_FILES=$(find ./package/kernel/mac80211/ ./package/network/config/ -type f -name "mac80211.*" 2>/dev/null || true)
if [ -n "$SSID_FILES" ]; then
  # shellcheck disable=SC2086
  sed -i "s/\.ssid=.*/\.ssid=$WRT_WIFI/g" $SSID_FILES
  echo "WiFi 默认 SSID 已改为 ${WRT_WIFI}"
else
  echo "-- 未找到 mac80211 配置文件，跳过 SSID 修改"
fi
