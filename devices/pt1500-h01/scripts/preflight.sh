#!/bin/bash
# ================================================================
# preflight.sh —— PT1500-H01 静态自检（单机型版）
# 在仓库根目录运行；可选 env WRT=上游源码树 做第 6 节深度校验。
# 任何 FAIL 都会让 CI 在编译前终止（workflow 的 Run static preflight 步骤）。
# ================================================================
set -uo pipefail
# 本脚本位于 devices/pt1500-h01/scripts/，配置与文件都相对 devices/pt1500-h01
DEV_DIR="$(cd "$(dirname "$0")/.." && pwd)"
REPO_ROOT="$(cd "$DEV_DIR/../.." && pwd)"
cd "$DEV_DIR"

FAILS=0
FAILED_MSGS=()
ok()   { echo "  OK   $*"; }
bad()  { echo "  FAIL $*"; FAILS=$((FAILS+1)); FAILED_MSGS+=("$*"); }
warn() { echo "  WARN $*"; }
sec()  { echo "=== $* ==="; }

# ---------------------------------------------------------------
sec "1. 项目结构完整性"
WF=$(find "$REPO_ROOT/.github/workflows" -maxdepth 1 -name '*pt1500*.yml' 2>/dev/null | head -1)
for f in diy-part1.sh diy-part2.sh \
         configs/pt-1500-h01.config configs/extra-packages.config \
         scripts/preflight.sh scripts/verify-fit-boot.py \
         files/etc/uci-defaults/99-pt1500-h01-fit; do
  [ -f "$f" ] && ok "$f" || bad "缺 $f"
done
[ -n "$WF" ] && ok "workflow 文件: $WF" || bad "缺 .github/workflows/*.yml"
# 单机型版：属于其它机型的板级资产不该再出现
for gone in board files/lib/firmware files/etc/init.d \
            configs/rtl9617c-r10-only.config \
            scripts/apply-board.sh scripts/overlay-wifi-driver.sh \
            scripts/patch-upstream.sh scripts/verify-rf-tables.py; do
  [ -e "$gone" ] && bad "残留 $gone（单机型版应已删除）" || ok "已清理 $gone"
done

# ---------------------------------------------------------------
sec "2. 换行符（CRLF 曾让 CI 秒挂）"
python3 - <<'PY' && ok "所有文本文件均为 LF" || bad "存在 CRLF 文件"
import pathlib, sys
bad = [str(p) for p in pathlib.Path('.').rglob('*')
       if p.is_file()
       and '.git' not in p.parts          # .git 二进制对象天然含 \r，跳过
       and '.idea' not in p.parts         # 本地 IDE 配置，CI 无此目录
       and '.workbuddy' not in p.parts    # 本地记忆目录，非仓库内容
       and p.suffix.lower() != '.bin'
       and b'\r' in p.read_bytes()]
for b in bad[:5]: print("    CR:", b)
sys.exit(1 if bad else 0)
PY
[ -f "$REPO_ROOT/.gitattributes" ] && grep -q 'eol=lf' "$REPO_ROOT/.gitattributes" \
  && ok ".gitattributes 锁定 LF" || bad "缺 .gitattributes / 未锁定 LF"

# ---------------------------------------------------------------
sec "3. 配置关键符号"
CFG=configs/pt-1500-h01.config
EXTRA_CFG=configs/extra-packages.config
for sym in CONFIG_TARGET_rtl9617c=y CONFIG_TARGET_ARCH_PACKAGES=\"aarch64_cortex-a53\" \
           CONFIG_PACKAGE_fitblk=y \
           CONFIG_PACKAGE_rtl9617c-pon-control=y \
           CONFIG_PACKAGE_luci-app-rtl9617c-pon=y CONFIG_PACKAGE_luci-ssl=y \
           CONFIG_PACKAGE_uhttpd=y \
           CONFIG_LUCI_LANG_zh_Hans=y; do
  grep -q "^${sym}$" "$CFG" && ok "$sym" || bad "$CFG 缺 $sym"
done
! grep -q '^CONFIG_PACKAGE_uboot-envtools=y$' "$CFG" \
  && ok "uboot-envtools 未启用" || bad "uboot-envtools 必须关闭"
# H10 没有无线和 USB：这些包一个都不该出现
for pkg in kmod-rtl-ax-ap wpad-mesh-openssl wpad-basic-mbedtls \
           kmod-usb-storage kmod-usb-storage-uas kmod-fs-ext4 kmod-fs-vfat \
           luci-app-samba4 samba4-server vsftpd luci-theme-fluent; do
  grep -qE "^CONFIG_PACKAGE_${pkg}=y$" "$CFG" \
    && bad "$CFG 含 ${pkg}（H10 无无线/USB/存储共享，不该编）" \
    || ok "未含 ${pkg}"
done
# 机型由基础配置决定（单机型仓库）：必须恰好选中 1 个，且就是 PT1500-H01
n_devcfg=$(grep -cE '^CONFIG_TARGET_rtl9617c_generic_DEVICE_[A-Za-z0-9_]+=y$' "$CFG" || true)
[ "$n_devcfg" = "1" ] \
  && ok "配置选中 1 个机型" \
  || bad "$CFG 选中 ${n_devcfg} 个机型（必须恰好 1 个）"
grep -q '^CONFIG_TARGET_rtl9617c_generic_DEVICE_youhua_pt1500_h01_2p5g=y$' "$CFG" \
  && ok "配置机型 = youhua_pt1500_h01_2p5g" \
  || bad "$CFG 未选中 youhua_pt1500_h01_2p5g"
# 状态页温度增强（上游方案：toys feed 挂件 + 10_system.js 覆盖层）
#   status-temp  → CPU 温度行，来自 rtl9617c_toys feed，依赖 luci.rtl9617c-system 与 pon 包
#   10_system.js → PON 温度 + CPU 频率/占用 + 机型映射，整文件覆盖 LuCI 默认系统页
# 两者分工：覆盖层只显示 PON 温度（transceiver.temperature_raw），CPU 温度交给挂件，
# 所以覆盖层里不该出现 temperature_mC（那是 CPU 温度字段），否则同一页会有两行温度。
grep -q '^CONFIG_PACKAGE_luci-app-rtl9617c-status-temp=y$' "$CFG" \
  && ok "CPU 温度挂件 status-temp 已启用" \
  || bad "$CFG 缺 luci-app-rtl9617c-status-temp（toys feed 的包没开）"
SYSJS=files/www/luci-static/resources/view/status/include/10_system.js
test -f "$SYSJS" \
  && ok "状态页覆盖层 10_system.js 在位" || bad "缺 $SYSJS（PON 温度/频率不显示）"
grep -q 'luci\.rtl9617c-pon' "$SYSJS" \
  && ok "覆盖层读取 PON 温度（luci.rtl9617c-pon）" || bad "10_system.js 缺 PON 数据源"
grep -q 'temperature_raw' "$SYSJS" \
  && ok "覆盖层使用 DDMI 原始温度（s16/256）" || bad "10_system.js 未读 transceiver.temperature_raw"
! grep -q 'temperature_mC' "$SYSJS" \
  && ok "覆盖层不重复显示 CPU 温度（交给 status-temp）" \
  || bad "10_system.js 也显示 CPU 温度，会与 status-temp 重复"

# 主题：argon（默认）+ bootstrap 都常驻基础配置
grep -q '^CONFIG_PACKAGE_luci-theme-argon=y$' "$CFG" \
  && grep -q '^CONFIG_PACKAGE_luci-i18n-argon-config-zh-cn=y$' "$CFG" \
  && grep -q '^CONFIG_PACKAGE_luci-theme-bootstrap=y$' "$CFG" \
  && ok "argon（默认）+ bootstrap 双主题 + 中文语言包" \
  || bad "$CFG 缺主题或 argon 中文语言包"
! grep -q '^CONFIG_PACKAGE_luci-app-argon-config=y$' "$CFG" \
  && ok "未写 argon-config 虚拟包（由主题 PROVIDES）" \
  || bad "$CFG 仍写 luci-app-argon-config=y（虚拟名会被 defconfig 丢）"

# ---- 额外插件开关机制（extra_plugins）----
# 基础配置只留平台必需包；可开关的插件必须在清单里，
# 且不能同时以 =y 出现在基础配置里（否则"关闭"靠 not set 覆盖，语义容易看错）。
n_list=0
n_overlap=0
while IFS= read -r line; do
  line="${line%$'\r'}"
  case "$line" in ''|\#*) continue ;; esac
  sym="${line%%=*}"
  n_list=$((n_list + 1))
  if grep -q "^${sym}=y$" "$CFG"; then
    bad "基础配置里 ${sym#CONFIG_PACKAGE_} 也是 =y（应只出现在 $EXTRA_CFG）"
    n_overlap=$((n_overlap + 1))
  fi
done < "$EXTRA_CFG"
[ "$n_list" -gt 0 ] && ok "额外插件清单 $n_list 项" || bad "$EXTRA_CFG 为空"
[ "$n_overlap" -eq 0 ] && ok "清单与基础配置无重叠"
grep -q '^apply_extra_list()' diy-part2.sh \
  && ok "diy-part2 有 apply_extra_list" || bad "diy-part2 缺 apply_extra_list"
grep -q 'EXTRA_PLUGINS:-true' diy-part2.sh \
  && ok "diy-part2 读取 EXTRA_PLUGINS（默认 true）" || bad "diy-part2 未读取 EXTRA_PLUGINS"

# 机型只在配置里定：diy-part2 不得写死 PROFILE，必须从 .config 读取
grep -qE '^PROFILE=[A-Za-z0-9_]+$' diy-part2.sh \
  && bad "diy-part2 仍写死 PROFILE=（机型只应在 configs/pt-1500-h01.config 里决定）" \
  || ok "diy-part2 未写死机型"
grep -q 'PROFILE=$(grep' diy-part2.sh \
  && ok "diy-part2 从 .config 读取机型" \
  || bad "diy-part2 未从 .config 读取机型"

# ---------------------------------------------------------------
sec "4. workflow 结构与防回归"
if [ -z "$WF" ]; then
  bad "没有 workflow 文件可检查"
else
  grep -q 'configs/pt-1500-h01.config' "$WF" \
    && ok "引用基础配置" || bad "未引用 configs/pt-1500-h01.config"
  grep -q 'extra_plugins:' "$WF" \
    && ok "存在 extra_plugins 开关" || bad "缺 extra_plugins 输入"
  grep -q 'EXTRA_PLUGINS' "$WF" \
    && ok "workflow 传递 EXTRA_PLUGINS" || bad "workflow 未传递 EXTRA_PLUGINS"
  grep -q 'REPO_URL: https://github.com/crysister/rtl9617c-immortalwrt.git' "$WF" \
    && ok "上游为 crysister/rtl9617c-immortalwrt" \
    || bad "workflow 上游地址不对"
  grep -q 'source_branch:' "$WF" \
    && ok "分支输入 source_branch 在位" || bad "缺 source_branch 输入"
  grep -q 'REPO_BRANCH: .*github.event.inputs.source_branch' "$WF" \
    && ok "REPO_BRANCH 跟随 source_branch（默认 master）" \
    || bad "REPO_BRANCH 未跟随 source_branch 输入"
  grep -qE "default: 'master'" "$WF" \
    && ok "source_branch 默认 master" || bad "source_branch 默认值不是 master"
  ! grep -q 'matrix:' "$WF" \
    && ok "无 matrix（单机型）" || bad "workflow 仍有 matrix（单机型不需要）"
  ! grep -q 'target_model:' "$WF" \
    && ok "无 target_model 输入（单机型固定）" || bad "workflow 仍有 target_model 输入"
  grep -q 'TARGET_MODEL: youhua_pt1500_h01_2p5g' "$WF" \
    && ok "TARGET_MODEL 固定为 H10" || bad "TARGET_MODEL 不是固定值"
  grep -q 'diy-part1.sh' "$WF" && grep -q 'diy-part2.sh' "$WF" \
    && ok "diy 两段式已接入" || bad "diy 两段式缺失"
  ! grep -q 'Verify WiFi RF tables' "$WF" \
    && ok "无射频表校验步骤（H10 无无线）" || bad "workflow 仍有射频表校验"
  grep -q 'dl 缓存\|dl cache\|pt1500h01-dl-' "$WF" \
    && ok "dl 缓存已启用" || bad "dl 缓存缺失"
  grep -q 'verify-fit-boot.py' "$WF" \
    && ok "产物可启动性校验已接入" || bad "缺 FIT 可启动性校验"
  # rootfs 脚本必须有 +x，否则首启不执行
  grep -q 'chmod 0755' "$WF" \
    && ok "workflow 给 rootfs 脚本补执行权限" || bad "workflow 未 chmod rootfs 脚本"
  grep -q 'ROOTFS_EXEC_OK' "$WF" \
    && ok "镜像内脚本权限断言在位" || bad "缺 ROOTFS_EXEC_OK 权限断言"
  # 产物必须附上本次实际生效的 .config 与构建元信息（排查/复现都靠它）
  grep -q 'Config-final.txt' "$WF" \
    && ok "产物附带最终 .config" || bad "workflow 未把 Config-final.txt 放进产物"
  grep -q 'build-info.txt' "$WF" \
    && ok "产物附带 build-info.txt" || bad "workflow 未生成 build-info.txt"
  # 可复现性：源码要记全 SHA，feeds 要记各仓库 commit（feeds 是浮动分支）
  grep -q 'SOURCE_FULL' "$WF" \
    && ok "build-info 记录源码全 SHA" || bad "缺 SOURCE_FULL（短 SHA 复现易挑错）"
  grep -q 'FEEDS=' "$WF" \
    && ok "build-info 记录 feeds commit" || bad "build-info 未记录 feeds 版本"
  grep -q 'rm -rf feeds' "$WF" \
    && ok "feeds 增量失败有全量回退" || bad "feeds update 失败无回退（上游 rebase 会直接中断）"
  # 产物保留上游默认文件名（不带时间戳）：Release 同名覆盖，不会堆积
  grep -q 'squashfs-sysupgrade\.itb' "$WF" \
    && ok "固件产物名用上游默认（无时间戳）" || bad "固件产物名异常"
  # 只上传一份全套 artifact：单件 .itb 包与整套几乎同大小，纯冗余
  ! grep -q 'name: sysupgrade-itb-' "$WF" \
    && ok "artifact 只有一份全套（无冗余单件包）" \
    || bad "仍在额外上传 sysupgrade-itb 单件 artifact"
  ! grep -q "date '+%Y%m%d-%H%M'" "$WF" \
    && ok "未对产物文件名加时间戳" || bad "仍在给产物文件名加时间戳"
  # Release 先传后删 + 护栏
  grep -q 'Record release asset whitelist' "$WF" \
    && grep -q 'Prune stale release assets' "$WF" \
    && ok "Release 先传后删（清单+清理）" || bad "缺 Release 清理步骤"
  grep -q 'PRUNE_RELEASE' "$WF" \
    && ok "存在 prune_release 开关" || bad "缺 prune_release 开关"
fi

# ---------------------------------------------------------------
sec "5. 编译加速（ccache）与 rootfs 脚本"
grep -q 'CONFIG_CCACHE=y' diy-part2.sh \
  && ok "diy-part2 启用 CONFIG_CCACHE" || bad "缺 CONFIG_CCACHE=y"
grep -q 'CONFIG_DEVEL=y' diy-part2.sh \
  && ok "diy-part2 同时打开 CONFIG_DEVEL（CCACHE 才可见）" || bad "缺 CONFIG_DEVEL=y"
grep -q 'CONFIG_AUTOREBUILD is not set' diy-part2.sh \
  && ok "diy-part2 关闭 AUTOREBUILD" || bad "缺 AUTOREBUILD 关闭"
grep -q 'openwrt/.ccache' "$WF" \
  && ok "ccache 缓存路径含源码根 .ccache" || bad "ccache 缓存路径不对（rules.mk 用 TOPDIR/.ccache）"
# 99 号脚本：board_name 必须是 H01 的真实值
grep -q 'youhua,pt1500-h01-2p5g' files/etc/uci-defaults/99-pt1500-h01-fit \
  && ok "99 号脚本 board_name = youhua,pt1500-h01-2p5g" \
  || bad "99 号脚本 board_name 不对（H01 匹配不到）"
! grep -q 'youhua,pt1570\|PT-1570\|pt-1570' files/etc/uci-defaults/99-pt1500-h01-fit \
  && ok "99 号脚本无旧机型残留" || bad "99 号脚本仍有旧机型分支"
sh -n files/etc/uci-defaults/99-pt1500-h01-fit \
  && ok "99 号脚本语法检查通过" || bad "99 号脚本语法错误"

# ---------------------------------------------------------------
sec "6. 源码树校验（可选，WRT=源码树时执行）"
if [ -n "${WRT:-}" ] && [ -d "$WRT/target/linux/rtl9617c" ]; then
  test -f "$WRT/target/linux/rtl9617c/dts/rtl9617c-pt1500-h01-2p5g.dts" \
    && ok "上游有 H01 DTS" || bad "上游缺 rtl9617c-pt1500-h01-2p5g.dts"
  grep -q 'youhua_pt1500_h01_2p5g' "$WRT/target/linux/rtl9617c/image/Makefile" \
    && ok "上游 image/Makefile 有 H10 Device" || bad "上游 image/Makefile 缺 H10"
  grep -q 'youhua,pt1500-h01-2p5g' \
       "$WRT/target/linux/rtl9617c/base-files/lib/upgrade/platform.sh" \
    && ok "sysupgrade 白名单含 H10" || bad "platform.sh 白名单缺 H10"
  grep -q 'fit_do_upgrade' \
       "$WRT/target/linux/rtl9617c/base-files/lib/upgrade/platform.sh" \
    && ok "platform.sh 使用 fit_do_upgrade 流程" \
    || bad "platform.sh 不是 fit_do_upgrade（系统内升级会静默失败）"
  grep -q '^CONFIG_UIMAGE_FIT_BLK=y$' "$WRT/target/linux/rtl9617c/config-6.18" \
    && ok "UIMAGE_FIT_BLK=y" || bad "缺 UIMAGE_FIT_BLK（root=/dev/fit0 挂不上）"
  grep -q '^CONFIG_MTD_ROOTFS_ROOT_DEV=y$' "$WRT/target/linux/generic/config-6.18" \
    && ok "MTD_ROOTFS_ROOT_DEV=y" || bad "缺 MTD_ROOTFS_ROOT_DEV"
  # diy-part1 的 DTS 自洽补丁：上游 DTS 缺 root= 与 fitblk 门闩，必须补上，
  # 否则固件刷进去挂根失败（真机验证过）。
  DTS_H01="$WRT/target/linux/rtl9617c/dts/rtl9617c-pt1500-h01-2p5g.dts"
  grep -q 'root=/dev/fit0' "$DTS_H01" \
    && ok "H10 DTS bootargs 含 root=/dev/fit0" \
    || bad "H10 DTS 缺 root=/dev/fit0（diy-part1 的 DTS 补丁没生效）"
  grep -q 'rootwait' "$DTS_H01" \
    && ok "H10 DTS bootargs 含 rootwait" || bad "H10 DTS 缺 rootwait"
  grep -q 'u-boot,version' "$DTS_H01" \
    && ok "H10 DTS 含 u-boot,version（fitblk 门闩）" \
    || bad "H10 DTS 缺 u-boot,version（fitblk 不会注册 /dev/fit0）"
  # 单机型版不注入任何东西，源码树里不该出现我们的 patch/驱动
  ! test -d "$WRT/target/linux/rtl9617c/files-6.18/drivers/net/wireless/realtek/rtl_ax_ap" \
    && ok "未注入 rtl_ax_ap 驱动（符合单机型预期）" \
    || bad "源码树里出现了 rtl_ax_ap（单机型版不该注入）"
else
  echo "  SKIP 未指定 WRT（CI 中 workflow 会校验同样内容）"
fi

# ---------------------------------------------------------------
echo
if [ "$FAILS" -eq 0 ]; then
  echo "PREFLIGHT_OK=True"
  exit 0
else
  echo
  echo "---- 失败项汇总（共 $FAILS 条） ----"
  for m in "${FAILED_MSGS[@]}"; do
    echo "  FAIL $m"
    echo "::error::preflight: $m"
  done
  echo "PREFLIGHT_OK=False fails=$FAILS"
  exit 1
fi
