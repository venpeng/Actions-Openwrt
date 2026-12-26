#!/usr/bin/env bash
# =============================================================
# scripts/verify-config.sh —— defconfig 之后的配置校验（ZWRT / 创维 SK-D840N）
#
# 目的：把「几小时后才在编译期炸」的问题提前到 30 秒内暴露。
#   defconfig 会静默丢弃源码树里不存在的符号 —— 机型选错、feeds 没装全、
#   插件名写错，全都表现为「编译成功但固件里没有」。
#
# 用法: verify-config.sh <openwrt目录> <extra_plugins:true|false>
# 硬失败：板型不对、机型符号没选上
# 软提示：额外插件缺失（只 warning，不阻断）
# =============================================================

set -uo pipefail

OW="${1:-.}"
EXTRA="${2:-false}"

CI_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
EXTRA_FILE="${EXTRA_FILE:-$CI_DIR/../config/extra-packages.config}"

BOARD="${BOARD:-zte}"
SUBTARGET="${SUBTARGET:-zx279133}"
CONF="${BOARD}_${SUBTARGET}"
DEVICE="${DEVICE:-skyworth_sk-d840n}"

cd "$OW" || { echo "::error::无法进入 $OW"; exit 1; }
[ -f .config ] || { echo "::error::缺少 .config"; exit 1; }

FAIL=0

echo "========================================"
echo "配置校验"
echo "========================================"

# ---- 1) 板型 ----
B=$(grep -m1 '^CONFIG_TARGET_BOARD=' .config | cut -d'"' -f2)
S=$(grep -m1 '^CONFIG_TARGET_SUBTARGET=' .config | cut -d'"' -f2)
echo "target     : ${B:-?}/${S:-?}"
if [ "$B" != "$BOARD" ] || [ "$S" != "$SUBTARGET" ]; then
  echo "::error::目标平台不是 ${BOARD}/${SUBTARGET}，基础配置可能被改坏了"
  FAIL=1
fi

# ---- 2) 机型 ----
if grep -qx "CONFIG_TARGET_${CONF}_DEVICE_${DEVICE}=y" .config; then
  echo "选中机型   : ${DEVICE} ✅"
else
  echo "::error::机型 ${DEVICE} 在 defconfig 后被丢弃 —— 当前源码树里没有这个设备符号"
  echo "         defconfig 会回落到该子目标的默认机型，出来的是别的机器的固件，必须中止"
  echo "         实际选中："
  grep "^CONFIG_TARGET_${CONF}_DEVICE_.*=y" .config | sed 's/^/           /'
  FAIL=1
fi

# ---- 3) 内核版本（ZWRT zte 目标当前是 7.3）----
K=$(grep -oE '^CONFIG_LINUX_[0-9_]+=y' .config | head -1 | sed 's/^CONFIG_LINUX_//; s/=y$//; s/_/./g')
echo "内核       : ${K:-?}"
case "$K" in
  7.3) ;;
  6.*|7.*) echo "::warning::内核是 ${K}，不是预期的 7.3（ZWRT 升级了内核？确认 patches-7.3 还在）" ;;
  *) echo "::warning::没有识别到 CONFIG_LINUX_* 内核版本符号" ;;
esac

# ---- 4) 语言 ----
grep -q '^CONFIG_LUCI_LANG_zh_Hans=y' .config && echo "中文界面   : 已启用 ✅" \
  || echo "::warning::CONFIG_LUCI_LANG_zh_Hans 未启用，LuCI 将是英文"

# ---- 5) 额外插件 ----
if [ "$EXTRA" = "true" ]; then
  MISS=""
  TOTAL=0
  while IFS= read -r line; do
    line="${line%$'\r'}"
    case "$line" in ''|\#*) continue ;; esac
    SYM="${line%%=*}"
    VAL="${line#*=}"
    [ "$VAL" = "y" ] || continue
    TOTAL=$((TOTAL + 1))
    grep -qx "${SYM}=y" .config || MISS="$MISS ${SYM#CONFIG_PACKAGE_}"
  done < "$EXTRA_FILE"

  if [ -n "$MISS" ]; then
    echo "::warning::以下额外插件在 defconfig 后没进 .config（feeds 里没有该包）:$MISS"
    echo "         固件仍会正常产出，只是少这几个插件"
  else
    echo "额外插件   : ${TOTAL} 项全部就位 ✅"
  fi
else
  echo "额外插件   : 已按要求关闭"
fi

# ---- 5c) 主题：bootstrap + argon（argon 为默认），不要 design ----
# argon 的 LUCI_DEPENDS 带 +wget-any，缺 wget-ssl 会被 defconfig 整个丢掉；
# argon 包自带 30_luci-theme-argon，首启会把 mediaurlbase 指向 /luci-static/argon。
for sym in luci-theme-argon luci-theme-bootstrap wget-ssl; do
  if grep -qx "CONFIG_PACKAGE_${sym}=y" .config; then
    echo "主题包     : ${sym} ✅"
  else
    echo "::error::${sym} 没进 .config（argon 依赖 wget-any，缺 wget-ssl 会被丢弃）"
    FAIL=1
  fi
done
# design 在机型 DEVICE_PACKAGES 里，靠 gen-config 从 pon-onus.mk 摘掉；
# 直接查源码树比查 .config 更接近 rootfs 实际会装什么。
if [ -f target/linux/zte/image/pon-onus.mk ]; then
  if grep -q 'luci-theme-design' target/linux/zte/image/pon-onus.mk; then
    echo "::error::pon-onus.mk 的 DEVICE_PACKAGES 里仍有 luci-theme-design"
    echo "         DEVICE_PACKAGES 是 image 层强制的，.config 关不掉，固件里会多出 design"
    FAIL=1
  else
    echo "设计主题   : 已从 DEVICE_PACKAGES 移除 ✅"
  fi
fi

# ---- 5d) 代理：清单包含 luci-app-prism 才编 prism；homeproxy 与 ZWRT 不兼容已停用 ----
PRISM_ENABLED=0
if [ "$EXTRA" = "true" ] && grep -qE '^CONFIG_PACKAGE_luci-app-prism=y' "$EXTRA_FILE"; then
  PRISM_ENABLED=1
  if grep -qx 'CONFIG_PACKAGE_luci-app-prism=y' .config; then
    echo "代理       : prism（luci-app-prism）✅"
  else
    echo "::error::清单包含 luci-app-prism，但 CONFIG_PACKAGE_luci-app-prism 没进 .config（源码树缺包或依赖被丢弃？）"
    FAIL=1
  fi
  if grep -qx 'CONFIG_PACKAGE_kmod-npu-tun=y' .config; then
    echo "NPU 加速   : kmod-npu-tun ✅"
  else
    echo "::warning::kmod-npu-tun 未进 .config，prism 的 NPU 直通可能不可用"
  fi
elif [ "$EXTRA" = "true" ]; then
  echo "代理       : 清单未包含 luci-app-prism（不编 prism，也不内置内核）"
else
  echo "代理       : 已随额外插件关闭"
fi
if [ "$EXTRA" = "true" ] && grep -qx 'CONFIG_PACKAGE_luci-app-homeproxy=y' .config; then
  echo "::error::luci-app-homeproxy 被选中了 —— homeproxy 与 ZWRT 不兼容（开启会断网），必须为 not set"
  FAIL=1
fi

# ---- 5e) Prism 内核（prism-cores）：清单包含 luci-app-prism 时自动内置 mihomo + sing-box ----
if [ "$PRISM_ENABLED" = "1" ]; then
  if grep -qx 'CONFIG_PACKAGE_prism-cores=y' .config; then
    echo "Prism 内核 : 已内置 mihomo + sing-box（prism-cores）✅"
  else
    echo "::error::CONFIG_PACKAGE_prism-cores 没进 .config（package/fxfall/prism-cores 缺失、依赖 luci-app-prism 被丢弃，或 Fetch Prism cores 步骤未执行）"
    FAIL=1
  fi
elif [ "$EXTRA" = "true" ]; then
  if grep -qx 'CONFIG_PACKAGE_prism-cores=y' .config; then
    echo "::error::清单未包含 luci-app-prism，但 CONFIG_PACKAGE_prism-cores=y 仍被编入（应随 prism 关闭）"
    FAIL=1
  else
    echo "Prism 内核 : 未启用（清单未包含 luci-app-prism）"
  fi
else
  echo "Prism 内核 : 已随额外插件关闭"
fi

# ---- 5f) 硬件调频插件（luci-app-zte-oc；默认关闭，仅提供手动调频入口）----
if [ "$EXTRA" = "true" ]; then
  if grep -qx 'CONFIG_PACKAGE_luci-app-zte-oc=y' .config; then
    echo "调频插件   : luci-app-zte-oc ✅（默认未启用）"
  else
    echo "::error::CONFIG_PACKAGE_luci-app-zte-oc 没进 .config（源码树缺包或依赖被丢弃？）"
    FAIL=1
  fi
else
  echo "调频插件   : 已随额外插件关闭"
fi

# ---- 5g) NPU 行为审计插件（luci-app-zte-audit + zte-audit 守护进程）----
if [ "$EXTRA" = "true" ]; then
  if grep -qx 'CONFIG_PACKAGE_luci-app-zte-audit=y' .config; then
    echo "行为审计   : luci-app-zte-audit ✅"
  else
    echo "::error::CONFIG_PACKAGE_luci-app-zte-audit 没进 .config（源码树缺包或依赖被丢弃？）"
    FAIL=1
  fi
  if grep -qx 'CONFIG_PACKAGE_zte-audit=y' .config; then
    echo "审计守护   : zte-audit ✅"
  else
    echo "::error::CONFIG_PACKAGE_zte-audit 没进 .config（审计守护进程未编译，界面不可用）"
    FAIL=1
  fi
else
  echo "行为审计   : 已随额外插件关闭"
fi

# ---- 5h) Wi-Fi Mesh 控制端（luci-app-zmesh + zmeshd + zmeshd-ir + zmesh-ctl）----
#   机型无 Wi-Fi，zmesh 只作控制端纳管远端节点；依赖缺一个界面就打不开/后端失败
if [ "$EXTRA" = "true" ]; then
  for sym in luci-app-zmesh zmeshd zmeshd-ir zmesh-ctl ucode-mod-nl80211; do
    if grep -qx "CONFIG_PACKAGE_${sym}=y" .config; then
      echo "Mesh       : ${sym} ✅"
    else
      echo "::error::CONFIG_PACKAGE_${sym} 没进 .config（源码树缺包或依赖被丢弃？）"
      FAIL=1
    fi
  done
else
  echo "Mesh       : 已随额外插件关闭"
fi

# ---- 7) 体积粗估（rootfs 包清单行数，仅参考）----
echo "包配置行数 : $(grep -c '^CONFIG_PACKAGE_.*=y' .config)"

echo "========================================"
if [ "$FAIL" -ne 0 ]; then
  echo "::error::配置校验未通过，终止构建"
  exit 1
fi
echo "✅ 配置校验通过"
