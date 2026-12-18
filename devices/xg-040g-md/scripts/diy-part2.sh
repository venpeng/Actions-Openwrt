#!/bin/bash
# ================================================================
# diy-part2.sh —— 默认值定制（.config 加载后运行，cwd = ponwrt 根）
#   1) 时区 CST-8 / Asia/Shanghai
#   2) 概览页 CPU 行 USR/SYS + 每核
#   固件版本信息保持源码默认，不追加作者/构建时间后缀。
# ================================================================

set -euo pipefail

echo "=========================================="
echo "默认值定制：时区 + 概览页 CPU (diy-part2.sh)"
echo "=========================================="

# 1. 改 config_generate 默认值（首次开机生成的 /etc/config/system）
CFG="package/base-files/files/bin/config_generate"

if [ -f "$CFG" ]; then
  # 兼容 @system[-1]（旧）与 @system[0]（OpenWrt 21+）
  sed -i "s/option timezone.*/option timezone 'CST-8'/" "$CFG"
  sed -i "s/option zonename.*/option zonename 'Asia\/Shanghai'/" "$CFG"
  echo "✅ config_generate 默认时区 -> CST-8 / Asia/Shanghai"
else
  echo "::warning::未找到 $CFG，跳过默认值修改"
fi

# 2. uci-defaults：保留旧配置升级时也强制刷成中国时区
mkdir -p files/etc/uci-defaults
cat > files/etc/uci-defaults/99-timezone-cn <<'EOF'
#!/bin/sh
uci -q batch <<'UCI'
set system.@system[0].zonename='Asia/Shanghai'
set system.@system[0].timezone='CST-8'
commit system
UCI
exit 0
EOF
chmod +x files/etc/uci-defaults/99-timezone-cn
echo "✅ uci-defaults 时区脚本已写入"

# 3. 亚洲时区数据库（LuCI 显示与时区切换需要）
if [ -f .config ]; then
  sed -i '/^CONFIG_PACKAGE_zoneinfo-asia=/d; /^# CONFIG_PACKAGE_zoneinfo-asia is not set/d' .config
  echo "CONFIG_PACKAGE_zoneinfo-asia=y    # 亚洲时区数据库（中国时区需要）" >> .config
  echo "✅ zoneinfo-asia 已加入 .config"

  # libffi：见 diy-part1.sh。python3 的 _ctypes 要 ffi.h / libffi.pc，
  # 打开 target 版让 Build/InstallDev 把头文件装进 staging_dir。
  sed -i '/^CONFIG_PACKAGE_libffi=/d; /^# CONFIG_PACKAGE_libffi is not set/d' .config
  echo "CONFIG_PACKAGE_libffi=y           # python3 _ctypes 需要 ffi.h / libffi.pc" >> .config
  echo "✅ libffi 已加入 .config"
fi

# ---------------------------------------------------------
# 4. 概览页「CPU 使用率」行：USR/SYS + 每核明细
# 只把 popen("top -n1") 改指到 files/sbin/cpuusage，前端与 ACL 不动。
# 纯显示层，找不到目标只 warning，不让它把几小时的构建搞挂。
# ---------------------------------------------------------
SCRIPTS_DIR="$(cd "$(dirname "$0")" && pwd)"
PATCH_CPUUSAGE="$SCRIPTS_DIR/patch-luci-cpuusage.sh"
if [ -f "$PATCH_CPUUSAGE" ]; then
  PONWRT_DIR=. bash "$PATCH_CPUUSAGE" || true
else
  echo "::warning::未找到 $PATCH_CPUUSAGE，跳过概览页 CPU 使用率行定制"
fi

# 固件版本信息（DISTRIB_DESCRIPTION / OPENWRT_RELEASE）保持源码默认，不做改写。

# 用 -f 不用 -x：git checkout / Windows 打包会丢可执行位。
# || true：本文件是 set -euo pipefail，子脚本返回非 0 会让整轮构建中断，
# 而加密只是可选增强。
[ -f "$SCRIPTS_DIR/diy-part2-crypto.sh" ] && . "$SCRIPTS_DIR/diy-part2-crypto.sh" || true

echo "🎉 diy-part2.sh 执行完毕"
