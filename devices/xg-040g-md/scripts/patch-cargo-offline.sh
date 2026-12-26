#!/usr/bin/env bash
# =============================================================
# patch-cargo-offline.sh —— 放宽 rust 包的「禁止联网」限制
#
#   背景一：openwrt-fttr 的 Makefile 用 cargo install --locked --frozen。
#   --frozen = 锁版本 + 禁止联网，只认 CARGO_HOME 里已有的 crate；
#   而 dl/cargo 缓存只增不减，上游在 Cargo.lock 加新依赖时缓存里没有：
#     Caused by: failed to download `core_detect v1.0.0`
#     Caused by: attempting to make an HTTP request, but --frozen was specified
#
#   背景二：上游 2026-12 新 Rust 构建系统（include/rust-package.mk）把
#   CARGO_HOME 从 dl/cargo 改成 staging_dir/hostpkg/cargo，并且默认给所有
#   cargo 调用加 --offline：
#     CARGO_PKG_ARGS = $(if $(PKG_SKIP_DOWNLOAD),,--offline)
#   要求每个包自带 vendor tarball。但 pon_userspace 的 airoha-pon-daemons
#   0.3.0 没有任何 vendor（Build/Prepare 只拷 Cargo.toml/lock/src），
#   依赖的 aes / cmac 等 13 个 crate 在新 CARGO_HOME 里不存在，于是：
#     error: no matching package named `aes` found ...
#     as a reminder, you're using offline mode (--offline) ...
#     make[2]: *** [Makefile:49: .../airoha-pon-daemons-0.3.0/.built] Error 101
#   （airoha-ponctl 无外部依赖所以能过，daemons 才挂）
#
#   这里只摘掉 --frozen / --offline，--locked 保留（版本仍锁死，结果可复现）。
#   扫描范围包含 include/（新构建系统把 --offline 放在 include/rust-package.mk）。
#   注释行不动。
# ⚠ 这是 CI 侧兜底。更正统的做法在包侧：Build/Prepare 里 cargo fetch --locked
#   把 crate 拉进 CARGO_HOME，编译阶段再用 --frozen。
#   用法: bash patch-cargo-offline.sh <openwrt_dir>
# =============================================================

set -u

OW="${1:-$PWD}"
cd "$OW" || { echo "::error::无法进入 $OW"; exit 1; }

# 只匹配「非注释行」里的 --frozen / --offline，避免改动注释文字
PAT='^[[:space:]]*[^#[:space:]].*(--frozen|--offline)'
# 只看构建脚本本身：build_dir / staging_dir 里是解压出来的副本，改了没用
# include/ 是新构建系统放 rust-package.mk 的地方（--offline 就在这里）
DIRS="include package feeds"
LIST=$(grep -rlE -- "$PAT" \
         --include=Makefile --include='*.mk' \
         $DIRS 2>/dev/null \
       | grep -v -e '/build_dir/' -e '/staging_dir/' || true)

if [ -z "$LIST" ]; then
  echo "树里没有 Makefile 使用 --frozen / --offline，跳过"
  exit 0
fi

echo "===== 以下文件包含离线参数 ====="
printf '%s\n' "$LIST" | sed 's/^/  /'

CHANGED=0
while IFS= read -r f; do
  [ -n "$f" ] || continue
  [ -f "$f" ] || continue
  # 只有真的改了才计数：sed 后比对一下
  BEFORE=$(md5sum "$f" | cut -d' ' -f1)
  # 只改非注释行，保留 --locked
  sed -i -E '/^[[:space:]]*#/!s/--frozen//g; /^[[:space:]]*#/!s/--offline//g' "$f"
  AFTER=$(md5sum "$f" | cut -d' ' -f1)
  if [ "$BEFORE" != "$AFTER" ]; then
    CHANGED=$((CHANGED + 1))
    echo "已放宽: $f"
    # 把改完的那几行打出来，方便核对没把别的参数一起吃掉
    grep -nE 'cargo (install|build|fetch)|CARGO_PKG_ARGS' "$f" | head -5 | sed 's/^/    /'
  fi
done <<< "$LIST"

echo "共处理 $CHANGED 个文件（--locked 保留，仅去掉禁止联网的部分）"

# 复核：还有没有漏网的（比如参数被拼在变量里、跨行续行）
LEFT=$(grep -rlE -- "$PAT" \
         --include=Makefile --include='*.mk' \
         $DIRS 2>/dev/null \
       | grep -v -e '/build_dir/' -e '/staging_dir/' || true)
if [ -n "$LEFT" ]; then
  echo "::warning::仍有文件包含离线参数（可能是跨行拼接，需人工确认）："
  printf '%s\n' "$LEFT" | sed 's/^/  /'
fi

# 新构建系统专项复核：include/rust-package.mk 去掉 --offline 后，
# 所有没有 vendor 的 Rust 包（airoha-pon-daemons 等）才能在编译期联网拉 crate
if [ -f include/rust-package.mk ]; then
  if grep -qE -- "$PAT" include/rust-package.mk; then
    echo "::warning::include/rust-package.mk 仍带 --offline，无 vendor 的 Rust 包会以 Error 101 失败"
  else
    echo "include/rust-package.mk: 已去掉 --offline（--locked 保留）"
  fi
fi

exit 0
