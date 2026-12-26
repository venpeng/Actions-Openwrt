#!/usr/bin/env bash
# =============================================================
# 构建失败诊断：把「真实错误行 + build.log 末尾 40 行 + 子目录日志」
# 写进 GitHub Actions 注解（Annotations）与 Job Summary。
#
# 由各 workflow 的 "Report build failure" 步骤（if: failure()）调用，
# 行为与 build-040g-md.yml 里内联的 Report build failure 保持一致：
#   - 从 build-logs/build.log 抽取真实错误行，写成 ::error:: 注解（最多 4 条）
#   - 自动把 OpenWrt 子目录日志（$BUILD_ROOT/openwrt/logs）收集到
#     build-logs/openwrt-logs（若 workflow 已经收集过则跳过）
#   - 把摘要写进 $GITHUB_STEP_SUMMARY
#
# 环境变量（均可选，有默认值）:
#   DEVICE_NAME   机型名（默认 unknown）
#   PROFILE       profile 名（写进摘要表格）
#   BUILD_ROOT    源码根（默认 /workdir），据此定位 openwrt/logs
#   OPENWRT_DIR   覆盖 openwrt 源码目录（默认 $BUILD_ROOT/openwrt）
#   BUILD_LOGS    日志目录（默认 $GITHUB_WORKSPACE/build-logs）
#   ARTIFACT_NAME 完整日志 artifact 名（默认 build-logs-<DEVICE_NAME>-<run_id>）
# =============================================================
set -u

WS="${GITHUB_WORKSPACE:-$PWD}"
LOGDIR="${BUILD_LOGS:-$WS/build-logs}"
LOG="$LOGDIR/build.log"
DEV="${DEVICE_NAME:-unknown}"
PROF="${PROFILE:-}"
RUN_ID="${GITHUB_RUN_ID:-0}"
SERVER="${GITHUB_SERVER_URL:-https://github.com}"
REPO="${GITHUB_REPOSITORY:-}"
ARTIFACT="${ARTIFACT_NAME:-build-logs-${DEV}-${RUN_ID}}"

if [ ! -f "$LOG" ]; then
  echo "没有 build-log（失败发生在编译之前），跳过诊断"
  echo "::error::构建失败，但没有编译日志 —— 看上方失败步骤的输出"
  exit 0
fi

# ---- 1) 收集 OpenWrt 子目录日志 ----
# -jN 非 verbose 时 build.log 只有一行 "ERROR: <子目录> failed to build."，
# 真错在 openwrt/logs/<子目录>/*.txt（rules.mk 的 BUILD_LOG_DIR，CONFIG_BUILD_LOG 默认开）。
OWRT="${OPENWRT_DIR:-${BUILD_ROOT:-/workdir}/openwrt}"
WLOGS="$OWRT/logs"
DEST="$LOGDIR/openwrt-logs"
FAILED_SUBS="$(grep -oE 'ERROR: [^ ]+ failed to build' "$LOG" | sed 's/^ERROR: //; s/ failed to build$//' | awk '!seen[$0]++' || true)"
FIRST_FAIL="$(printf '%s\n' "$FAILED_SUBS" | grep -v '^$' | head -1 || true)"

if [ -d "$WLOGS" ] && [ ! -d "$DEST" ]; then
  mkdir -p "$DEST" 2>/dev/null || true
  while IFS= read -r wf; do
    [ -n "$wf" ] || continue
    wrel="${wf#"$WLOGS"/}"
    mkdir -p "$DEST/$(dirname "$wrel")" 2>/dev/null || true
    cp -f "$wf" "$DEST/$wrel" 2>/dev/null || true
  done <<< "$(find "$WLOGS" -name error.txt -type f 2>/dev/null || true)"
  # 首个失败子目录的完整日志才是上下文；其余子目录太大，不带
  if [ -n "$FIRST_FAIL" ] && [ -d "$WLOGS/$FIRST_FAIL" ]; then
    mkdir -p "$DEST/$FIRST_FAIL" 2>/dev/null || true
    cp -f "$WLOGS/$FIRST_FAIL/"*.txt "$DEST/$FIRST_FAIL/" 2>/dev/null || true
  fi
  echo "已收集 OpenWrt 子目录日志（首个失败子目录: ${FIRST_FAIL:-未知}）"
fi

# ---- 2) 抽取真实错误行 ----
KLOG="$(find "$DEST" -name 'compile.txt' -size +0c -print 2>/dev/null | head -1 || true)"
ERRS="$(grep -nE '(^|[[:space:]])(ERROR:|error:|\*\*\* .*Error [0-9]+|make(\[[0-9]+\])?: \*\*\*)|unable to select packages|no such package|Image too big' \
          "$LOG" | tail -20 | tr -d '\r' || true)"

if [ -n "${KLOG:-}" ] && [ -f "$KLOG" ]; then
  # 先抓「一眼就是根因」的特征行（kconfig EOF / OOM / 缺文件），
  # 再补最后几条通用 error —— 只取末尾会被 *** Error 1 这类包装行占满。
  KROOT="$(grep -nE '(Error in reading or end of file|Restart config|No space left on device|Killed|Cannot open .*root-|undefined reference to)' \
             "$KLOG" | head -3 | tr -d '\r' || true)"
  KGENERIC="$(grep -nE '(error:|Error [0-9]+|\*\*\* )' "$KLOG" | tail -3 | tr -d '\r' || true)"
  if [ -n "$KROOT$KGENERIC" ]; then
    # KROOT 放最后：注解只保留末尾 4 条，先让根因特征行活下来
    ERRS="$(printf '%s\n%s\n%s' "$ERRS" "$KGENERIC" "$KROOT")"
  fi
fi

# ---- 3) 注解（run 页面首屏可见；单步最多 10 条，只发最后 4 条）----
if [ -n "$ERRS" ]; then
  while IFS= read -r l; do
    [ -n "$l" ] || continue
    # % 是 workflow command 的转义符，不转义会把注解吃掉
    echo "::error::$(printf '%s' "$l" | sed 's/%/%25/g' | cut -c1-300)"
  done <<< "$(tail -4 <<< "$ERRS")"
else
  echo "::error::没匹配到 ERROR/Error 行，见 Summary 里的日志末尾"
fi

# ---- 4) Job Summary ----
{
  echo "## ❌ 编译失败：\`${DEV}\`"
  echo ""
  echo "| 项 | 值 |"
  echo "| --- | --- |"
  echo "| run | [${RUN_ID}](${SERVER}/${REPO}/actions/runs/${RUN_ID}) |"
  if [ -n "$PROF" ]; then echo "| profile | \`${PROF}\` |"; fi
  echo "| artifact | \`${ARTIFACT}\` ← run 页面最底部 **Artifacts** 区，保留 14 天 |"
  echo ""
  echo "### 真实错误行"
  echo '```text'
  echo "${ERRS:-（没匹配到 ERROR/Error 行，看下面末尾）}"
  echo '```'
  echo ""
  echo "### build.log 末尾 40 行"
  echo '```text'
  tail -40 "$LOG" | tr -d '\r'
  echo '```'
  if [ -n "${KROOT:-}" ]; then
    echo ""
    echo "### 子目录日志里的关键行（kconfig 追问 / OOM / 缺文件）"
    echo '```text'
    printf '%s\n' "$KROOT"
    echo '```'
  fi
  if [ -n "${KLOG:-}" ] && [ -f "${KLOG:-}" ]; then
    echo ""
    echo "### 子目录编译日志末尾 40 行 —— 真错通常在这里"
    echo '```text'
    tail -40 "$KLOG" | tr -d '\r'
    echo '```'
  fi
} >> "${GITHUB_STEP_SUMMARY:-/dev/null}"

echo "失败摘要已写入 Job Summary（artifact: ${ARTIFACT}）"
