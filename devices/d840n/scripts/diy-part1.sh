#!/usr/bin/env bash
# =============================================================
# scripts/diy-part1.sh —— feeds 更新「之前」的自定义钩子（ZWRT / 创维 SK-D840N）
#
# 运行位置：源码 clone 完成 → 本脚本 → ./scripts/feeds update -a
# 当前工作目录：/workdir/openwrt
#
# 可用的环境变量：
#   SOURCE / SOURCE_NAME  源码名（zwrt）
#   REPO_URL              源码地址
#   BRANCH / REPO_BRANCH  源码分支（next / master ...）
#   DEVICE                机型（skyworth_sk-d840n）
#   EXTRA_PLUGINS         true / false
#
# 典型用途：
#   - 换 feeds 源（国内镜像 / 指定分支）
#   - 给 feeds.conf.default 追加第三方 feed
#   - 改源码树里的默认配置（package/base-files/...）
#
# 注意：ZWRT 的 feeds.conf.default 已经把 packages / luci 等钉在提交上，
#       当前保持上游原样，不做任何替换。
# =============================================================

set -euo pipefail

# 环境变量兜底：脚本被单独调用（或 workflow 改了变量名）时不要被 set -u 打断
SOURCE_NAME="${SOURCE_NAME:-${SOURCE:-zwrt}}"
REPO_URL="${REPO_URL:-（未设置）}"
BRANCH="${BRANCH:-${REPO_BRANCH:-next}}"
DEVICE="${DEVICE:-skyworth_sk-d840n}"
EXTRA_PLUGINS="${EXTRA_PLUGINS:-false}"

echo "== diy-part1 =="
echo "源码: ${SOURCE_NAME} (${REPO_URL})"
echo "分支: ${BRANCH}"
echo "机型: ${DEVICE} / 额外插件: ${EXTRA_PLUGINS}"

# 在下面写你的改动，例如：
#   sed -i 's#https://github.com/immortalwrt/packages.git#https://gitee.com/mirrors/immortalwrt-packages.git#' feeds.conf.default
#   echo 'src-git passwall https://github.com/xiaorouji/openwrt-passwall.git' >> feeds.conf.default

echo "diy-part1 完成"
