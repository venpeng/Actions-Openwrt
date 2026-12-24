#!/usr/bin/env bash
# =============================================================
# scripts/diy-part2.sh —— .config 生成后、make defconfig 之前的钩子
#                          （ZWRT / 创维 SK-D840N）
#
# 运行位置：gen-config.sh 写好 .config → 本脚本 → make defconfig
# 当前工作目录：/workdir/openwrt
#
# 可用的环境变量：
#   SOURCE / SOURCE_NAME  源码名（zwrt）
#   REPO_URL              源码地址
#   BRANCH / REPO_BRANCH  源码分支（next / master ...）
#   DEVICE                机型（skyworth_sk-d840n）
#   EXTRA_PLUGINS         true = 写入 config/extra-packages.config 里的插件
#                         false = 全部写成 "# CONFIG_x is not set"
#   PRISM_CORES           true = 额外编译 prism-cores 包（内置 mihomo + sing-box 内核）
#                         false = 不内置，启动后在 prism 界面在线安装（默认）
#
# 本脚本负责：
#   1) 按 extra_plugins 开关把 config/extra-packages.config 逐条写入 .config
#   2) 其它默认值定制（改默认 LAN IP / 主机名 / WiFi SSID 等）也放这里
#
# 注意：机型与基础配置由 gen-config.sh 管，这里只补它不管的东西；
#       所有写入必须在 defconfig 之前完成，否则会被重新展开剔除。
# =============================================================

set -euo pipefail

SOURCE_NAME="${SOURCE_NAME:-${SOURCE:-zwrt}}"
REPO_URL="${REPO_URL:-（未设置）}"
BRANCH="${BRANCH:-${REPO_BRANCH:-next}}"
DEVICE="${DEVICE:-skyworth_sk-d840n}"
EXTRA_PLUGINS="${EXTRA_PLUGINS:-false}"
PRISM_CORES="${PRISM_CORES:-false}"

CI_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
EXTRA_FILE="${EXTRA_FILE:-$CI_DIR/../config/extra-packages.config}"

echo "== diy-part2 =="
echo "机型: ${DEVICE} / 额外插件: ${EXTRA_PLUGINS}"

[ -f .config ] || { echo "::error::当前目录没有 .config（cwd=$(pwd)），gen-config.sh 未先执行？"; exit 1; }
[ -f "$EXTRA_FILE" ] || { echo "::error::额外插件清单不存在: $EXTRA_FILE"; exit 1; }

# ---------------------------------------------------------------
# 写一个 Kconfig 符号：先删同名行（=值 与 is not set 两种形态）再追加
# ---------------------------------------------------------------
set_config() {
  local sym="$1" val="${2:-y}"
  sed -i "\|^${sym}=|d; \|^# ${sym} is not set$|d" .config
  if [ "$val" = "n" ]; then
    echo "# ${sym} is not set" >> .config
  else
    echo "${sym}=${val}" >> .config
  fi
}

# 逐行应用清单文件（忽略注释/空行，去掉可能的 CR）
#   支持两种条目：
#     CONFIG_PACKAGE_x=y                正常写入
#     # CONFIG_PACKAGE_x is not set     显式关闭（用于「默认会被 defconfig 打开」的项）
apply_list() {
  local file="$1" mode="$2" line sym val
  while IFS= read -r line; do
    line="${line%$'\r'}"
    if [[ "$line" == "# CONFIG_"*" is not set" ]]; then
      sym="${line#\# }"; sym="${sym% is not set}"
      set_config "$sym" n
      continue
    fi
    case "$line" in ''|\#*) continue ;; esac
    sym="${line%%=*}"
    val="${line#*=}"
    [ "$sym" = "$line" ] && continue          # 没有 = 号，跳过
    [ "$mode" = "off" ] && val="n"
    set_config "$sym" "$val"
  done < "$file"
}

# ---------------------------------------------------------------
# 1) 额外插件：开启写 =y，关闭全部置为 not set
# ---------------------------------------------------------------
if [ "$EXTRA_PLUGINS" = "true" ]; then
  apply_list "$EXTRA_FILE" on
  echo "✅ 额外插件: 开启（清单 $(grep -cE '^CONFIG_' "$EXTRA_FILE") 项写入 .config）"

  # 代理固定 prism（luci-app-prism，支持 NPU 直通）；
  # homeproxy / sing-box 与 ZWRT 不兼容（开启会断网），显式置 n
  set_config CONFIG_PACKAGE_luci-app-prism y
  set_config CONFIG_PACKAGE_luci-app-homeproxy n
  set_config CONFIG_PACKAGE_sing-box n
  echo "✅ 代理: prism（luci-app-prism；NPU 直通依赖 kmod-npu-tun 由 Kconfig 自动选入）"

  # Prism 内核（mihomo + sing-box）：prism_cores=true（workflow 默认）时
  # 把预先下载并生成好的 prism-cores 包编进固件；false 则启动后在 prism 界面在线安装
  if [ "$PRISM_CORES" = "true" ]; then
    set_config CONFIG_PACKAGE_prism-cores y
    echo "✅ Prism 内核: 已内置 mihomo + sing-box（prism-cores，无需路由器在线下载）"
  else
    set_config CONFIG_PACKAGE_prism-cores n
    echo "✅ Prism 内核: 不内置（启动后在 prism 界面在线安装）"
  fi
else
  apply_list "$EXTRA_FILE" off
  set_config CONFIG_PACKAGE_luci-app-prism n
  set_config CONFIG_PACKAGE_luci-app-homeproxy n
  set_config CONFIG_PACKAGE_sing-box n
  set_config CONFIG_PACKAGE_prism-cores n
  echo "✅ 额外插件: 关闭（清单 $(grep -cE '^CONFIG_' "$EXTRA_FILE") 项全部置为 not set，代理 prism 也一并关闭）"
  if [ "$PRISM_CORES" = "true" ]; then
    echo "::warning::prism_cores=true 但 extra_plugins=false（prism 已关闭），内核不会内置"
  fi
fi

# ---------------------------------------------------------------
# 2) 其它默认值定制（按需取消注释）
#    cwd 为 openwrt 根目录，写相对路径即可；必须在 defconfig 之前完成。
# ---------------------------------------------------------------
# sed -i 's/192\.168\.1\.1/192.168.10.1/g' package/base-files/files/bin/config_generate
# sed -i "s/hostname='ImmortalWrt'/hostname='SK-D840N'/g" package/base-files/files/bin/config_generate

echo "diy-part2 完成"
