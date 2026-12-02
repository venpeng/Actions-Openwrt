#!/bin/bash
# ================================================================
# diy-part2.sh —— 默认值定制 + 配置定型（加载 .config 之后运行）
# 运行目录：OpenWrt 源码根（$BUILD_ROOT/openwrt）
#
# 单机型版（PT1500-H10）：
#   * 机型固定，没有 target_model 分支
#   * 没有 WiFi / USB / samba / vsftpd（这块板子没有这些硬件，配置里也不带）
#   * 上游 image/Makefile 已有 H10 的 Device 定义，这里只做"选中它、关掉别的"
# ================================================================
set -euo pipefail

# ---- 失败诊断 ----------------------------------------------------
# 断言失败时输出 GitHub 注解（::error::），run 页面顶部直接能看到原因，
# 不用翻几千行日志；ERR trap 兜住"没预想到会失败"的命令（如 make defconfig）。
# 注意 fail 里的 exit 不触发 ERR trap，所以不会重复报错。
fail() { echo "::error::diy-part2: $*" >&2; exit 1; }
trap 'rc=$?; [ "$rc" -eq 0 ] || echo "::error::diy-part2 意外失败 rc=$rc：$BASH_COMMAND" >&2' ERR

# 机型选择出问题时把现场一次性打全：
#   A. tmp/.config-target.in 里没有 DEVICE_xxx  -> 上游 image/Makefile 变了
#   B. 有，但 .config 里被丢掉                   -> defconfig 没采纳（依赖/choice 问题）
dev_diag() {
  {
    echo "---------- 机型选择诊断 ----------"
    printf 'PROFILE          = <%s>\n' "$PROFILE"
    printf '.config 行数      = %s\n' "$(wc -l < .config 2>/dev/null || echo '?')"
    echo "-- .config 里的 TARGET_* 符号 --"
    grep -nE '^CONFIG_TARGET_' .config 2>/dev/null | head -40 || true
    echo "-- .config 里的 DEVICE_* 行（含未选中的） --"
    grep -nE 'CONFIG_TARGET_[A-Za-z0-9_]+_DEVICE_' .config 2>/dev/null | head -20 || true
    echo "-- tmp/.config-target.in 里 rtl9617c 的定义 --"
    grep -nE 'TARGET_rtl9617c' tmp/.config-target.in 2>/dev/null | head -30 || true
    echo "-- tmp/.targetinfo 里 rtl9617c 的 profile（只看本 target 块）--"
    awk '/^Target: /{show = ($2 ~ /^rtl9617c/)} show' tmp/.targetinfo 2>/dev/null \
      | grep -E '^Target:|^Target-Profile:' | head -30 || true
    echo "----------------------------------"
  } >&2
}

ASSETS="${ASSETS:-$GITHUB_WORKSPACE}"

# ---- 额外插件开关 ------------------------------------------------
# workflow 输入 extra_plugins -> 环境变量 EXTRA_PLUGINS（true/false）。
# 清单与配置分层：configs/pt-1500-h10.config 只留平台必需包，
# 可开关的插件全部放在 configs/extra-packages.config，由这里注入。
EXTRA_PLUGINS="${EXTRA_PLUGINS:-true}"
# 清单路径按脚本自身位置推导（不依赖 GITHUB_WORKSPACE，本地也能直接跑）
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
EXTRA_FILE="${EXTRA_FILE:-$REPO_ROOT/configs/extra-packages.config}"

# 写一个 Kconfig 符号：先删同名行（`=值` 与 `is not set` 两种形态）再追加，
# 避免同一符号出现两次、后写的被 Kconfig 前一次的值带偏。
set_config() {
  local sym="$1" val="${2:-y}"
  sed -i "\|^${sym}=|d; \|^# ${sym} is not set$|d" .config
  if [ "$val" = "n" ]; then
    echo "# ${sym} is not set" >> .config
  else
    echo "${sym}=${val}" >> .config
  fi
}

# 逐行应用清单（忽略注释与空行，去掉 Windows CR）。
# mode=on 用清单里的值；mode=off 一律写成 not set —— 不是"跳过"，
# 否则基础配置里的残留 =y 会让"关掉额外插件"看起来没生效。
apply_extra_list() {
  local file="$1" mode="$2" line sym val
  while IFS= read -r line; do
    line="${line%$'\r'}"
    case "$line" in ''|\#*) continue ;; esac
    sym="${line%%=*}"
    val="${line#*=}"
    [ "$sym" = "$line" ] && continue
    [ "$mode" = "off" ] && val="n"
    set_config "$sym" "$val"
  done < "$file"
}

# ---- 机型：固定 PT1500-H10 --------------------------------------
# 上游 image/Makefile 里可能定义多个机型，defconfig 会按默认值一起选中。
# 这里只认 PROFILE 一个，其余在下方动态扫描关掉（不硬编码机型名，
# 上游以后增减机型都不用改本脚本）。
PROFILE=youhua_pt1500_h10_2p5g
MODEL_LABEL="PT1500-H10"

WRT_IP="${WRT_IP:-192.168.1.1}"
WRT_NAME="${WRT_NAME:-$MODEL_LABEL}"
WRT_TZ="${WRT_TZ:-<+08>-8}"
WRT_ZONENAME="${WRT_ZONENAME:-Asia/Shanghai}"
FW_AUTHOR="${FW_AUTHOR:-lu-1991}"
echo "TARGET_MODEL=$PROFILE (hostname=$MODEL_LABEL)"

CFG="package/base-files/files/bin/config_generate"

echo "=========================================="
echo "diy-part2: 默认值定制 + 配置定型"
echo "=========================================="

echo "---- [1/8] config_generate 默认值 ----"
# ---- 1. config_generate 默认值 ----
if [ -f "$CFG" ]; then
  sed -i "s/192\.168\.[0-9]*\.[0-9]*/$WRT_IP/g" "$CFG"
  sed -i "s|set system\.@system\[-1\]\.hostname='[^']*'|set system.@system[-1].hostname='$WRT_NAME'|" "$CFG"
  sed -i "s|timezone='[^']*'|timezone='$WRT_TZ'|" "$CFG"
  sed -i "s|zonename='[^']*'|zonename='$WRT_ZONENAME'|" "$CFG"
  sed -i \
    -e "s|time\.apple\.com|ntp.aliyun.com|g" \
    -e "s|time1\.google\.com|time1.cloud.tencent.com|g" \
    -e "s|time\.cloudflare\.com|ntp.ntsc.ac.cn|g" \
    -e "s|pool\.ntp\.org|cn.pool.ntp.org|g" "$CFG"
  echo "✅ IP=$WRT_IP hostname=$WRT_NAME tz=$WRT_TZ NTP=国内源"
else
  echo "::warning::未找到 $CFG，跳过默认值修改"
fi

echo "---- [2/8] apk 源声明 ----"
# ---- 2. apk 源声明 ----
mkdir -p files/etc/apk/repositories.d
{
  echo "# 本 target 架构 aarch64_cortex-a53，官方/国内镜像一般没有该目录，"
  echo "# 默认不启用任何外部源。配套内核模块与用户态包用同批 packages。"
} > files/etc/apk/repositories.d/distfeeds.list
echo "✅ distfeeds.list 已生成"

echo "---- [3/8] 固件版本号 ----"
# ---- 3. 固件版本号：追加作者与构建时间 ----
FW_BUILD_TIME="${FW_BUILD_TIME:-$(TZ=Asia/Shanghai date '+%Y-%m-%d %H:%M')}"
DESC_BODY='%D %V %C'
FW_DESC_SUFFIX="${FW_DESC_SUFFIX:-· ${FW_AUTHOR} · ${FW_BUILD_TIME}}"
FW_DESC_LINE="DISTRIB_DESCRIPTION='${DESC_BODY} ${FW_DESC_SUFFIX}'"
OSREL_LINE="OPENWRT_RELEASE=\"${DESC_BODY} ${FW_DESC_SUFFIX}\""
export FW_DESC_LINE OSREL_LINE
for f in package/base-files/files/etc/openwrt_release \
         package/base-files/files/usr/lib/os-release; do
  if [ -f "$f" ]; then
    if [ "${f##*/}" = "openwrt_release" ]; then
      perl -i -pe 's/^DISTRIB_DESCRIPTION=.*/$ENV{FW_DESC_LINE}/' "$f"
    else
      perl -i -pe 's/^OPENWRT_RELEASE=.*/$ENV{OSREL_LINE}/' "$f"
    fi
    echo "✅ 版本号模板已更新: $f"
  fi
done

echo "---- [4/8] 机型 profile ----"
# ---- 4. 机型 profile 双保险 ----
grep -q "^CONFIG_TARGET_rtl9617c_generic_DEVICE_${PROFILE}=y$" .config || \
  echo "CONFIG_TARGET_rtl9617c_generic_DEVICE_${PROFILE}=y" >> .config

echo "---- [5/8] ccache / initramfs ----"
# ---- 4b. 编译加速（ccache）与镜像范围（initramfs） ----
# ccache 的开关在上游 config/Config-devel.in 里是：
#     menuconfig DEVEL
#     config CCACHE
#         bool "Use ccache" if DEVEL        <-- 有 "if DEVEL"
# 也就是说 DEVEL=n 时该符号**不可见**，Kconfig 会把它强制回默认值 n，
# .config 里写的 CONFIG_CCACHE=y 会被 defconfig 改写成 "# ... is not set"。
# 2026-11-14 实测：只写 CCACHE=y 时，下面第 8 节的断言直接失败（job 25 秒退出）。
# 所以必须同时打开 DEVEL —— 它只是让"开发者选项"可见，不改默认产物。
sed -i '/^# CONFIG_DEVEL is not set$/d; /^CONFIG_DEVEL=/d' .config
echo "CONFIG_DEVEL=y" >> .config
# DEVEL=y 会顺带把 AUTOREBUILD 的默认值变成 y（config/Config-devel.in 里
# "bool ... if DEVEL" + "default y"）。CI 里它只会让 make 反复重编，显式关掉。
sed -i '/^# CONFIG_AUTOREBUILD is not set$/d; /^CONFIG_AUTOREBUILD=/d' .config
echo "# CONFIG_AUTOREBUILD is not set" >> .config
# ccache 缓存目录由 rules.mk 决定：CONFIG_CCACHE_DIR 为空时用 $(TOPDIR)/.ccache
# （即源码根的 .ccache），workflow 按这个路径做缓存。
sed -i '/^# CONFIG_CCACHE is not set$/d; /^CONFIG_CCACHE=/d' .config
echo "CONFIG_CCACHE=y" >> .config
echo "✅ ccache: 启用（DEVEL=y，AUTOREBUILD 关闭）"

# initramfs-recovery 要单独再编一遍内核（约多 8 分钟）。
# 默认不编；需要救砖镜像时在 Run workflow 里勾 build_initramfs。
if [ "${BUILD_INITRAMFS:-false}" = "true" ]; then
  sed -i '/^# CONFIG_TARGET_ROOTFS_INITRAMFS is not set$/d' .config
  echo "CONFIG_TARGET_ROOTFS_INITRAMFS=y" >> .config
  echo "✅ initramfs-recovery: 构建（+约 8 分钟）"
else
  sed -i '/^CONFIG_TARGET_ROOTFS_INITRAMFS=y$/d' .config
  echo "# CONFIG_TARGET_ROOTFS_INITRAMFS is not set" >> .config
  echo "✅ initramfs-recovery: 跳过（仅出 sysupgrade.itb）"
fi

echo "---- [6/8] 额外插件（extra_plugins=${EXTRA_PLUGINS}） ----"
# ---- 5. 额外插件：按开关把清单写进 .config（defconfig 之前） ----
# 必须放在 defconfig 之前：写进去的符号要被 defconfig 解析依赖，
# 依赖不满足的会被丢掉，随后第 8 节会把它报出来。
[ -f "$EXTRA_FILE" ] || fail "额外插件清单不存在: $EXTRA_FILE"
n_extra=$(grep -cE '^CONFIG_' "$EXTRA_FILE")
if [ "$EXTRA_PLUGINS" = "true" ]; then
  apply_extra_list "$EXTRA_FILE" on
  echo "✅ 额外插件: 开启（清单 ${n_extra} 项写入 .config）"
elif [ "$EXTRA_PLUGINS" = "false" ]; then
  apply_extra_list "$EXTRA_FILE" off
  echo "✅ 额外插件: 关闭（清单 ${n_extra} 项全部置为 not set）"
else
  fail "extra_plugins 只接受 true / false，当前是 <${EXTRA_PLUGINS}>"
fi

echo "---- [7/8] 两次 defconfig（最慢的一步） ----"
# ---- 5. 两次 defconfig + 丢包重新断言 ----
# uboot-envtools 的 host fw_printenv 在此 target 会挂，必须保持关闭
sed -i 's|^CONFIG_PACKAGE_uboot-envtools=y|# CONFIG_PACKAGE_uboot-envtools is not set|' .config

# 兜底：删掉 tmp/*.in 里指向已不存在文件的 source 行。kconfig 遇到这种行会
# "glob failed: No files found ..." 直接让 defconfig 退出 2（2026-12-01 实测）。
python3 - <<'PY'
import pathlib, re
for name in ('tmp/.config-package.in', 'tmp/.config-target.in', 'tmp/.config-feeds.in'):
    p = pathlib.Path(name)
    if not p.exists():
        continue
    out, removed = [], []
    for line in p.read_text(encoding='utf-8', errors='replace').splitlines(keepends=True):
        m = re.match(r'^\s*source\s+"([^"]+)"\s*$', line)
        if m and not pathlib.Path(m.group(1)).exists():
            removed.append(m.group(1))
            continue
        out.append(line)
    if removed:
        with open(p, 'w', encoding='utf-8', newline='\n') as f:
            f.write(''.join(out))
        print('  kconfig 清理 %s: %d 条失效 source（%s）'
              % (name, len(removed), ', '.join(removed[:3])))
PY

make defconfig
# 机型符号必须真的存在于 target 元数据里。不存在时 defconfig 不报错，只会把
# .config 里那行 DEVICE_xxx=y 静默丢掉，最后表现成"启用了 0 个机型"。
grep -q "^config TARGET_rtl9617c_generic_DEVICE_${PROFILE}\$" tmp/.config-target.in 2>/dev/null \
  || { dev_diag; fail "target 元数据里没有 DEVICE_${PROFILE}（上游 image/Makefile 变了？）"; }
# 兜底：defconfig 若把 target 三件套清掉（choice 的 reset/默认值变化），后面的
# "0 机型" 就是这么来的。重新写回再收一次，把这条路径堵死。
if ! grep -q '^CONFIG_TARGET_rtl9617c=y$' .config \
   || ! grep -q '^CONFIG_TARGET_rtl9617c_generic=y$' .config; then
  echo "  defconfig 丢掉了 TARGET 三件套，写回后重跑一次"
  {
    echo 'CONFIG_TARGET_rtl9617c=y'
    echo 'CONFIG_TARGET_rtl9617c_generic=y'
    echo 'CONFIG_TARGET_BOARD="rtl9617c"'
    echo 'CONFIG_TARGET_SUBTARGET="generic"'
  } >> .config
  make defconfig
fi
for sym in rtl9617c-pon-control luci-app-rtl9617c-pon luci-app-rtl9617c-qos-v2 \
           luci-ssl uhttpd fitblk tailscale \
           luci-app-tailscale-community luci-i18n-tailscale-community-zh-cn; do
  if ! grep -q "^CONFIG_PACKAGE_${sym}=y$" .config; then
    sed -i "/^# CONFIG_PACKAGE_${sym} is not set$/d; /^CONFIG_PACKAGE_${sym}=/d" .config
    echo "CONFIG_PACKAGE_${sym}=y" >> .config
    echo "  re-asserted $sym"
  fi
done
make defconfig

# 只构建所选机型：defconfig 会把 target 的默认机型一起选中，多产出其它 itb。
# 先补一次所选机型（defconfig 可能把它清成 not set），再关掉其余机型。
grep -q "^CONFIG_TARGET_rtl9617c_generic_DEVICE_${PROFILE}=y$" .config \
  || echo "CONFIG_TARGET_rtl9617c_generic_DEVICE_${PROFILE}=y" >> .config
# 动态扫描当前被选中的设备，关掉除 PROFILE 外的所有项
OTHER_DEVICES=$(grep -oE '^CONFIG_TARGET_rtl9617c_generic_DEVICE_[A-Za-z0-9_]+=y' .config \
  | sed 's/^CONFIG_TARGET_rtl9617c_generic_DEVICE_//; s/=y$//' || true)
for d in $OTHER_DEVICES; do
  [ "$d" = "$PROFILE" ] && continue
  sed -i "s|^CONFIG_TARGET_rtl9617c_generic_DEVICE_${d}=y$|# CONFIG_TARGET_rtl9617c_generic_DEVICE_${d} is not set|" .config
  echo "  关闭其它机型: $d"
done
n_dev=$(grep -cE '^CONFIG_TARGET_rtl9617c_generic_DEVICE_[A-Za-z0-9_]+=y$' .config || true)
if [ "$n_dev" != "1" ]; then
  dev_diag
  fail "启用了 $n_dev 个机型，必须只有 $PROFILE"
fi

echo "---- [8/8] 硬断言 ----"
# ---- 6. 硬断言（任何一条失败都说明配置被破坏，提前终止而不是编两小时后炸）----
echo "===== hard assertions ====="
# 虚拟包防御：miniupnpd 只有 PROVIDES，写裸名必被 defconfig 丢弃
! grep -q '^CONFIG_PACKAGE_miniupnpd=y$' .config \
  || fail "CONFIG_PACKAGE_miniupnpd=y 是虚拟包，必须写 miniupnpd-nftables"
grep -q "^CONFIG_TARGET_rtl9617c_generic_DEVICE_${PROFILE}=y$" .config \
  || fail "profile $PROFILE 未启用"
# defconfig 会把没有依赖的选项清掉，这里确认"加速"与"镜像范围"没被悄悄改回去
grep -q '^CONFIG_DEVEL=y$' .config \
  || fail "CONFIG_DEVEL 被 defconfig 丢弃（它不可见时 CONFIG_CCACHE 会连带失效）"
echo "  OK   CONFIG_DEVEL=y"
grep -q '^CONFIG_CCACHE=y$' .config \
  || fail "CONFIG_CCACHE 被 defconfig 丢弃（编译会慢很多）"
echo "  OK   CONFIG_CCACHE=y"
if grep -qE '^CONFIG_AUTOREBUILD=y$' .config; then
  fail "CONFIG_AUTOREBUILD 被 DEVEL 带成 y（会让 make 反复重编）"
fi
echo "  OK   AUTOREBUILD 已关闭"
if [ "${BUILD_INITRAMFS:-false}" = "true" ]; then
  grep -q '^CONFIG_TARGET_ROOTFS_INITRAMFS=y$' .config \
    || fail "勾了 build_initramfs 但 CONFIG_TARGET_ROOTFS_INITRAMFS 未启用"
  echo "  OK   initramfs-recovery 已启用"
else
  grep -q '^# CONFIG_TARGET_ROOTFS_INITRAMFS is not set$' .config \
    || fail "未勾 build_initramfs，但 initramfs 仍被启用（会多编一次内核）"
  echo "  OK   initramfs-recovery 已关闭"
fi
for sym in rtl9617c-pon-control luci-app-rtl9617c-pon luci-app-rtl9617c-qos-v2 \
           luci-ssl uhttpd fitblk tailscale \
           luci-app-tailscale-community luci-i18n-tailscale-community-zh-cn \
           luci-theme-argon luci-theme-bootstrap luci-i18n-argon-config-zh-cn; do
  grep -q "^CONFIG_PACKAGE_${sym}=y$" .config \
    || fail "$sym 在两次 defconfig 后被丢弃"
  echo "  OK   $sym"
done
# 主题两个都常驻基础配置（UI 基础设施，不随 extra_plugins 增减）：
# argon 包自带 30_luci-theme-argon，首次启动把 luci.main.mediaurlbase 设为
# /luci-static/argon —— 默认主题就是 argon；bootstrap 作为可切换的备用主题。
# 注意 argon 的 PKG_PROVIDES=luci-app-argon-config 是虚拟名，不单独断言。
echo "  OK   argon（默认）+ bootstrap 双主题"

# ---- 额外插件：按开关方向硬校验 ----
# 开关打开：清单里每一项都必须在（缺一个就说明 feeds 里没有该包，或依赖断了）
# 开关关闭：清单里任何一项都不许是 y（否则"关了插件"只是心理安慰）
miss_extra=""
leak_extra=""
n_list=0
while IFS= read -r line; do
  line="${line%$'\r'}"
  case "$line" in ''|\#*) continue ;; esac
  sym="${line%%=*}"
  n_list=$((n_list + 1))
  if [ "$EXTRA_PLUGINS" = "true" ]; then
    if ! grep -q "^${sym}=y$" .config; then
      miss_extra="$miss_extra ${sym#CONFIG_PACKAGE_}"
    fi
  else
    if grep -q "^${sym}=y$" .config; then
      leak_extra="$leak_extra ${sym#CONFIG_PACKAGE_}"
    fi
  fi
done < "$EXTRA_FILE"
if [ "$EXTRA_PLUGINS" = "true" ]; then
  [ -z "$miss_extra" ] || fail "额外插件在 defconfig 后被丢弃（feeds 里没有该包或依赖不满足）:${miss_extra}"
  echo "  OK   额外插件 ${n_list} 项全部就位"
else
  [ -z "$leak_extra" ] || fail "extra_plugins=false，但以下包仍为 y:${leak_extra}"
  echo "  OK   额外插件 ${n_list} 项已全部关闭"
fi

# ---- 中文语言包 ----
# luci.mk 里 luci-i18n-<app>-<lang> 的 DEFAULT:=LUCI_LANG_<lang>，
# 只要 CONFIG_LUCI_LANG_zh_Hans=y，宿主被选中时中文包会自动打开，无需逐个写死。
# 这里把结果打出来，等于对"中文界面是否完整"做一次可见确认（也防止有人
# 哪次重新导出配置把 LUCI_LANG 关掉却没人发现）。
n_zh=$(grep -cE '^CONFIG_PACKAGE_luci-i18n-[A-Za-z0-9_-]+-zh-cn=y$' .config || true)
echo "  中文语言包：${n_zh} 个"
grep -q '^CONFIG_PACKAGE_luci-i18n-base-zh-cn=y$' .config \
  || fail "luci-i18n-base-zh-cn 未启用，LuCI 基础界面会是英文"
if [ "$EXTRA_PLUGINS" = "true" ] && [ "$n_zh" -lt 8 ]; then
  echo "::warning::中文语言包只有 ${n_zh} 个（额外插件开启时预期 >=8），检查 defconfig 后 CONFIG_LUCI_LANG_zh_Hans 是否仍为 y"
fi
grep -q '^# CONFIG_PACKAGE_uboot-envtools is not set$' .config \
  || fail "uboot-envtools 必须关闭"
echo "  OK   uboot-envtools disabled"

# FIT rootfs 能不能挂上，取决于两个内核符号（上游自带，这里防回归）
grep -q '^CONFIG_UIMAGE_FIT_BLK=y$' target/linux/rtl9617c/config-6.18 \
  || fail "target config-6.18 缺少 CONFIG_UIMAGE_FIT_BLK=y"
grep -q '^CONFIG_MTD_ROOTFS_ROOT_DEV=y$' target/linux/generic/config-6.18 \
  || fail "generic config-6.18 缺少 CONFIG_MTD_ROOTFS_ROOT_DEV=y"
echo "  OK   UIMAGE_FIT_BLK + MTD_ROOTFS_ROOT_DEV"

# 空配置 defconfig 会把上游默认 target 的包写成显式 =y（污染源），反向断言
for bad in kmod-mac80211 kmod-cfg80211 kmod-mt7915e kmod-mt76-core \
           wpad-basic-mbedtls mt7981-wo-firmware eip197-mini-firmware; do
  if grep -qE "^CONFIG_PACKAGE_${bad}=(y|m)$" .config; then
    fail "检测到污染包 ${bad}（默认 target 的包残留）"
  fi
done
echo "  OK   无 mediatek/openwrt_one 残留包"

echo "===== key config ====="
grep -E '^CONFIG_TARGET_(BOARD|SUBTARGET)=' .config || true
cp .config "$ASSETS/Config-final.txt"
echo "🎉 diy-part2.sh 完成"
