#!/usr/bin/env bash
# =============================================================
# patch-rust-toolchain.sh —— 适配上游新 Rust 构建系统（tools/rust + include/rust-package.mk）
#
# 背景（2026-12 上游变动，与 workflow 无关）：
#   OpenWrt 主仓 429ccec264 "tools/rust: add Rust host compiler" + 32f1c26eb
#   "build: add Rust package build helpers" 把 Rust 工具链收进构建系统
#   （tools/rust、include/rust-package.mk / rust-values.mk）。
#   openwrt/packages 随后 3a9f8b5d4 "rust: remove the Rust toolchain" 删除
#   lang/rust（rust-package.mk / rust-values.mk / rust/host 包全没了），
#   immortalwrt/packages 在 2026-12-23 的 "Merge Official Source" 把它合进 master。
#   pbs05/openwrt-pon-userspace 的 Rust 包（airoha-ponctl / airoha-pon-daemons）
#   仍按老路径 include，make 解析 Makefile 时直接报：
#     make[2]: *** No rule to make target '.../feeds/packages/lang/rust/rust-package.mk'
#
# 判定：树里有 include/rust-package.mk（新构建系统）、feeds 里没有 lang/rust。
# 等价的官方迁移（见 openwrt/packages 的 "use the build system's Rust support"）：
#   1) include $(TOPDIR)/feeds/packages/lang/rust/rust-package.mk
#        → include $(INCLUDE_DIR)/rust-package.mk
#   2) 删掉老式 PKG_BUILD_DEPENDS:=rust/host（新的 rust-package.mk 自己按
#        RUST_PKG_BUILD_DEPENDS 加依赖，老 feed 的 rust/host 包已不存在）
#   3) DEPENDS 的 $(RUST_ARCH_DEPENDS) → $(RUST_PKG_DEPENDS)
#        （启用 tools/rust 且动态链 libstd 时自动带上 +libstd-rust 运行依赖）
# 幂等；旧 feed（lang/rust 还在）时完全不动。
# 用法: bash patch-rust-toolchain.sh <openwrt_dir>
# =============================================================
set -u

OW="${1:-$PWD}"
cd "$OW" || { echo "patch-rust-toolchain: 无法进入 $OW"; exit 0; }

NEW_MK="$PWD/include/rust-package.mk"
OLD_MK="$PWD/feeds/packages/lang/rust/rust-package.mk"

if [ ! -f "$NEW_MK" ]; then
  echo "Rust 适配: 树里没有 include/rust-package.mk（旧源码树），跳过"
  exit 0
fi
if [ -f "$OLD_MK" ]; then
  echo "Rust 适配: feeds/packages/lang/rust/rust-package.mk 仍在（旧 feed），保持老写法，不改"
  exit 0
fi

# 找出所有仍引用老路径的 Makefile（feeds 全量 + package/custom；符号链接目录 grep -r 不跟随）
FILES="$(grep -rl --include=Makefile 'lang/rust/rust-package\.mk' "$PWD/feeds" "$PWD/package" 2>/dev/null || true)"

if [ -z "$FILES" ]; then
  echo "Rust 适配: 没有 Makefile 引用老路径（feeds/packages/lang/rust），无需修改"
  exit 0
fi

CNT=0
for f in $FILES; do
  [ -f "$f" ] || continue
  # 1) include 路径改到构建系统；2) 删老式 PKG_BUILD_DEPENDS:=rust/host；3) 依赖变量换成 RUST_PKG_DEPENDS
  sed -i -E \
    -e 's#^[[:space:]]*include[[:space:]]+.*lang/rust/rust-package\.mk[[:space:]]*$#include $(INCLUDE_DIR)/rust-package.mk#' \
    -e '/^[[:space:]]*PKG_BUILD_DEPENDS[[:space:]]*:?=[[:space:]]*rust\/host[[:space:]]*$/d' \
    -e 's#\$\(RUST_ARCH_DEPENDS\)#$(RUST_PKG_DEPENDS)#g' \
    "$f"
  CNT=$((CNT + 1))
  echo "  ✅ 已适配新 Rust 构建系统: ${f#$PWD/}"
  # 残留提示：rust/host 组合写法等没被上面规则覆盖的情况
  if grep -q 'rust/host' "$f"; then
    echo "::warning::$f 仍引用 rust/host，请人工确认（新构建系统下该包已不存在）"
  fi
  if grep -q 'lang/rust/rust-package.mk' "$f"; then
    echo "::warning::$f include 路径未被改写，请人工确认"
  fi
done

echo "Rust 适配完成: 共改写 ${CNT} 个 Makefile"
# 另：机型 config 里必须同时启用 CONFIG_RUST_TOOLCHAIN_PREBUILT=y（见
# devices/xg-040g-md/config/*.config），否则 RUST_PKG_BUILD_DEPENDS 仍会去找
# 已删除的 rust/host 包
exit 0
