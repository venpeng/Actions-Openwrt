#!/bin/bash
#
# 基于 P3TERX/Actions-OpenWrt 模板改造
# File name: diy-part2.sh
# Description: RTL9617C OpenWrt DIY script part 2（在 .config 加载之后运行，cwd = openwrt 根目录）
#
#   1) 时区 Asia/Shanghai (CST-8)
#   2) 校验 files/www/iptv.m3u8 是否被带入（只校验，不生成）
#   3) 构建兼容补丁（与 HOT-POT1/RTL9617C-Build 同步，幂等）：
#        - Rust 1.96.1 Host/Compile 的 x.py 补 --set=llvm.download-ci-llvm=false
#        - rtl9617c-wfo 固件 CFLAGS 补 -fno-jump-tables（适配 clang>=19）
#
# 本仓库原则：**除下面这两项，其余全部保持 rtl9617c 上游默认**。
#   - 不改默认 LAN 地址（上游 192.168.1.1）
#   - 不改主机名（上游 OpenWrt）
#   - 不改主题（上游 luci feeds 默认已是 argon）
#   - 不加固件版本后缀（保持上游 DISTRIB_DESCRIPTION 原样）
#
# 想改其中任何一项时，在对应位置显式加回改写逻辑即可。

set -euo pipefail

echo "=========================================="
echo "默认值定制：时区 (diy-part2.sh)"
echo "=========================================="

# ---------------------------------------------------------
# 1. 修改 config_generate 的默认值（首次开机生成的 /etc/config/system）
#   只动时区，LAN / 主机名等保持上游。
# ---------------------------------------------------------
CFG="package/base-files/files/bin/config_generate"

if [ -f "$CFG" ]; then
  sed -i "s/option timezone.*/option timezone 'CST-8'/" "$CFG"
  sed -i "s/option zonename.*/option zonename 'Asia\/Shanghai'/" "$CFG"
  echo "✅ config_generate 默认时区 -> CST-8 / Asia/Shanghai"
else
  echo "::warning::未找到 $CFG，跳过默认值修改"
fi

# ---------------------------------------------------------
# 2. 校验 IPTV 列表已随 files/ 带入
#    workflow 在上一步已执行 `cp -a devices/pt1500-h01/files/. openwrt/files/`，OpenWrt
#    构建系统会把 files/ 的内容原样覆盖进 rootfs。这里只做存在性与内容校验，出问题早报错。
#    → 最终固件里的路径：/www/iptv.m3u8
#    → 访问地址：http://192.168.1.1/iptv.m3u8
# ---------------------------------------------------------
IPTV="files/www/iptv.m3u8"

if [ -f "$IPTV" ]; then
  if head -n 1 "$IPTV" | grep -q '^#EXTM3U'; then
    echo "✅ IPTV 列表已带入: /www/iptv.m3u8 ($(grep -c '^#EXTINF' "$IPTV") 个频道, $(wc -c < "$IPTV") 字节)"
  else
    echo "::error::$IPTV 首行不是 #EXTM3U，文件可能损坏"
    exit 1
  fi
else
  echo "::warning::files/www/iptv.m3u8 不存在，固件将不含 IPTV 列表"
fi

echo "=========================================="
echo "构建兼容补丁（diy-part2.sh）"
echo "=========================================="

# ---------------------------------------------------------
# 3.1 Rust 1.96.1：x.py dist 缺 --set=llvm.download-ci-llvm=false
#     根因：feed 里该参数只写在 Host/Configure（HOST_CONFIGURE_ARGS），真正执行的
#           Host/Compile x.py dist 没有它，bootstrap 会去 ci-artifacts.rust-lang.org
#           下载已被官清掉的 LLVM 产物（curl 404）。
#     注意：不能直接 grep '--set=llvm.download-ci-llvm=false'，因为 Configure 段本来就有，
#           要针对 --build-dir 那行判断是否已注入。
# ---------------------------------------------------------
RUST_MK="feeds/packages/lang/rust/Makefile"
if [ -f "$RUST_MK" ]; then
  # 取 --build-dir 那一行及其前一行拼接后做匹配（避免 grep|grep 在 pipefail 下被 SIGPIPE 干扰）
  RUST_XPY_CTX="$(grep -B1 -- '--build-dir $(HOST_BUILD_DIR)/build' "$RUST_MK" || true)"
  case "$RUST_XPY_CTX" in
    *--set=llvm.download-ci-llvm=false*)
      echo "⏭️ $RUST_MK 已含 download-ci-llvm=false，跳过"
      ;;
    *)
      sed -i 's|--build-dir $(HOST_BUILD_DIR)/build \\|--set=llvm.download-ci-llvm=false \\\n\t\t--build-dir $(HOST_BUILD_DIR)/build \\|' "$RUST_MK"
      echo "✅ 已修补 $RUST_MK（x.py dist 加 download-ci-llvm=false，本地编译 LLVM）"
      ;;
  esac
else
  echo "::warning::未找到 $RUST_MK，跳过 Rust 补丁"
fi

# ---------------------------------------------------------
# 3.2 rtl9617c-wfo PE 固件：clang>=19 会为 switch 生成跳转表（lw $1,$JTI; jr $1），
#     Taroko PE ISA 校验（check_pe_isa.py）禁止入口跳板外的间接 jr，导致固件校验失败。
#     加 -fno-jump-tables 让 clang>=19 也生成直接分支（等价 clang-18 默认行为）。
#     当前 ubuntu-24.04 runner 默认 clang-18 不会触发，属防御性补丁。
# ---------------------------------------------------------
WFO_FW_MK="feeds/rtl9617c/rtl9617c-wfo/firmware/Makefile"
if [ -f "$WFO_FW_MK" ]; then
  if ! grep -q -- '-fno-jump-tables' "$WFO_FW_MK"; then
    sed -i 's|-fno-unroll-loops \\|-fno-unroll-loops -fno-jump-tables \\|' "$WFO_FW_MK"
    echo "✅ 已修补 $WFO_FW_MK（CFLAGS 加 -fno-jump-tables）"
  else
    echo "⏭️ $WFO_FW_MK 已含 -fno-jump-tables，跳过"
  fi
else
  echo "::warning::未找到 $WFO_FW_MK，跳过 PE ISA 补丁"
fi

echo "=========================================="
echo "diy-part2.sh 完成"
echo "=========================================="
