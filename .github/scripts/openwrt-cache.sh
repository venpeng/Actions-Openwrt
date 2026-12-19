#!/usr/bin/env bash
# =============================================================
# .github/scripts/openwrt-cache.sh —— 全仓库统一的 OpenWrt 构建缓存脚本
#
# 所有机型 workflow 共用这一份，不再在各 devices/<机型>/scripts/ 里维护
# 不同的 cache.sh / pwrt-cache.sh / toolchain-fingerprint.sh。
#
# 缓存对象（与 VIKINGYFY/OpenWRT-CI 的目录契约一致）：
#   .ccache                 可选 ccache
#   staging_dir/host*       host 工具 + hostpkg（Go / Rust / Python 等宿主包）
#   staging_dir/tool*       交叉工具链
#   ── build_dir 不进缓存（太大），只把 host 包的戳记冻进
#      staging_dir/host/.builddir-stamps 随缓存走（freeze / thaw）
#
# key 结构（统一格式）：
#   prefix  = wrt-<机型>-<源码>-<分支>
#   工具链  = <prefix>-tc-<上游完整提交号>      精确命中 = 同一提交编的
#           = <prefix>-tc-<提交号>-early       工具链刚编完时的早期快照
#   下载    = <prefix>-dl-<ISO 年周号>          同周共享
#
# 环境变量（key 命令）：
#   CACHE_DEVICE   必填，机型标识（如 pt1500-h01 / acrh17-2305 / x60）
#   CACHE_SOURCE   可选，默认取 $SOURCE，其次从 $REPO_URL 提取 org/repo
#   CACHE_BRANCH   可选，默认取 $REPO_BRANCH，其次 $BRANCH
#
# 子命令：
#   key <openwrt目录>     计算 prefix / key / dl_key（写 GITHUB_OUTPUT / GITHUB_ENV）
#   prepare <openwrt目录> 恢复缓存后让 make 认账（还原戳镜像、刷 stamp、写 tmp/.build）
#   freeze <openwrt目录>  把 build_dir 里 host 包的戳冻进 staging_dir
#   rollover              按前缀只保留本次 key 与 dl_key，删掉旧代
#   status <openwrt目录>  打印缓存体积与工具链版本
# =============================================================

set -uo pipefail

CMD="${1:-}"
OW="${2:-$PWD}"

HOST_STAMP_MIRROR="staging_dir/host/.builddir-stamps"

out() {
  echo "$1"
  [ -n "${GITHUB_OUTPUT:-}" ] && echo "$1" >> "$GITHUB_OUTPUT"
  return 0
}

env_out() {
  [ -n "${GITHUB_ENV:-}" ] && echo "$1" >> "$GITHUB_ENV"
  return 0
}

slug() { printf '%s' "${1:-unknown}" | tr -c 'A-Za-z0-9._-' '-'; }

source_value() {
  if [ -n "${CACHE_SOURCE:-}" ]; then
    printf '%s' "$CACHE_SOURCE"
  elif [ -n "${SOURCE:-}" ]; then
    printf '%s' "$SOURCE"
  elif [ -n "${REPO_URL:-}" ]; then
    printf '%s' "$REPO_URL" | sed -E 's#^[a-zA-Z]+://##; s#^[^/]+/##; s#\.git$##'
  else
    printf 'unknown'
  fi
}

branch_value() {
  if [ -n "${CACHE_BRANCH:-}" ]; then
    printf '%s' "$CACHE_BRANCH"
  elif [ -n "${REPO_BRANCH:-}" ]; then
    printf '%s' "$REPO_BRANCH"
  elif [ -n "${BRANCH:-}" ]; then
    printf '%s' "$BRANCH"
  else
    printf 'unknown'
  fi
}

cache_prefix() {
  local device source branch
  device="$(slug "${CACHE_DEVICE:?缺 CACHE_DEVICE（workflow env 里必须设置）}")"
  source="$(slug "$(source_value)")"
  branch="$(slug "$(branch_value)")"
  printf 'wrt-%s-%s-%s' "$device" "$source" "$branch"
}

# ---------------------------------------------------------------
# key —— prefix + 提交号（工具链）；下载按周
# ---------------------------------------------------------------
cmd_key() {
  [ -d "$OW" ] || { echo "::error::缓存 key：源码目录不存在: $OW"; exit 1; }
  cd "$OW" || exit 1

  mkdir -p .ccache

  local commit prefix key dl_key week
  commit=$(git rev-parse HEAD 2>/dev/null) || {
    echo "::error::无法取得上游提交号（$OW 不是 git 仓库？）"; exit 1; }
  prefix=$(cache_prefix)
  key="${prefix}-tc-${commit}"
  week=$(date -u +%Y%V)
  dl_key="${prefix}-dl-${week}"

  out "commit=$commit"
  out "prefix=$prefix"
  out "key=$key"
  out "tc_key=$key"
  out "dl_key=$dl_key"
  out "week=$week"
  env_out "CACHE_PREFIX=$prefix"
  env_out "CACHE_KEY=$key"
  env_out "CACHE_DL_KEY=$dl_key"

  echo "========================================"
  echo "机型     : ${CACHE_DEVICE}"
  echo "源码     : $(source_value)"
  echo "分支     : $(branch_value)"
  echo "上游提交 : $commit"
  echo "前缀     : $prefix"
  echo "工具链键 : $key"
  echo "下载键   : $dl_key"
  echo "========================================"
}

# ---------------------------------------------------------------
# build_dir 的 host 包戳镜像
#   host 包四个戳：INSTALLED（staging_dir/.../stamp）随缓存走；
#   .prepared* / .configured / .built 在 build_dir，不进缓存。
#   不冻它们，恢复后 make 会认为没编过 → Go/Rust 整条链重新自举。
#   只冻 0 字节空文件（约 200KB 以内），不解冻目录内容。
# ---------------------------------------------------------------
cmd_freeze() {
  [ -d "$OW" ] || { echo "::error::源码目录不存在: $OW"; exit 1; }
  cd "$OW" || exit 1

  rm -rf "$HOST_STAMP_MIRROR"
  mkdir -p "$HOST_STAMP_MIRROR"

  local n=0 rel
  while IFS= read -r -d '' f; do
    rel="${f#./}"
    mkdir -p "$HOST_STAMP_MIRROR/$(dirname "$rel")"
    cp -a "$f" "$HOST_STAMP_MIRROR/$rel" 2>/dev/null || continue
    n=$((n + 1))
  done < <(find build_dir/host build_dir/hostpkg \
             -maxdepth 2 -type f \
             \( -name '.prepared*' -o -name '.configured' -o -name '.built' \) \
             -print0 2>/dev/null)

  echo "已冻结 build_dir 戳 ${n} 个（$(du -sh "$HOST_STAMP_MIRROR" 2>/dev/null | cut -f1)）-> $HOST_STAMP_MIRROR"
  [ "$n" -gt 0 ] || echo "::warning::一个戳都没找到 —— build_dir 可能已被清理，下一轮 host 包仍会重编"
}

thaw_host_stamps() {
  [ -d "$HOST_STAMP_MIRROR" ] || return 0
  local n=0 rel
  while IFS= read -r -d '' f; do
    rel="${f#./}"
    mkdir -p "$(dirname "$rel")"
    cp -a "$HOST_STAMP_MIRROR/$rel" "$rel" 2>/dev/null || continue
    n=$((n + 1))
  done < <(cd "$HOST_STAMP_MIRROR" && find . -type f -print0)
  echo "已还原 build_dir 戳 ${n} 个"
  [ "$n" -gt 0 ] || echo "::warning::戳镜像存在但还原 0 个"
}

host_self_check() {
  local host_ok=true toolchain_ok=true go_hit hostbins
  go_hit=$(find staging_dir -path '*/bin/go' \( -type f -o -type l \) 2>/dev/null | head -1)
  echo "=== host 工具链自检 ==="
  [ -n "$go_hit" ] && echo "  go : $go_hit" || echo "  go : 不存在（无 Go 包的机型可忽略）"

  # ⚠ 不能检查 staging_dir/host/bin/gcc：OpenWrt 的 host 编译器是系统 gcc
  #   （/usr/bin/gcc），tools/ 不产出 staging_dir/host/bin/gcc。之前这里
  #   把缺失当异常并 rm -rf staging_dir/host，导致缓存命中后 host 工具被
  #   整个删掉、tools 全量重编（f7005 第二次构建 tools/flex 失败的根因）。
  #   现在只做非破坏性检查：缺东西只告警，具体重编交给 make 自己判断。
  hostbins=$(ls -1 staging_dir/host/bin 2>/dev/null | wc -l)
  if [ "${hostbins:-0}" -gt 0 ] || ls staging_dir/host/stamp/*_installed >/dev/null 2>&1; then
    echo "  host  : staging_dir/host 在位（bin 下 ${hostbins} 项）"
  else
    host_ok=false
    echo "::warning::缓存里 staging_dir/host 似乎不完整（bin 为空且无 installed 戳）—— 本轮 make 会补编 tools"
  fi

  if ls staging_dir/toolchain-*/bin/*-gcc >/dev/null 2>&1; then
    echo "  cross : $(ls staging_dir/toolchain-*/bin/*-gcc | head -1)"
  else
    toolchain_ok=false
    echo "::warning::缓存里缺交叉工具链 gcc —— 本轮会补编 toolchain"
  fi
  [ "$host_ok" = true ] && [ "$toolchain_ok" = true ] && echo "✅ host 工具与交叉工具链在位"
  # 供 workflow 判断是否跳过工具链编译（x60 等步骤会读这两个输出）
  out "host_ok=$host_ok"
  out "toolchain_ok=$toolchain_ok"
}

# ---------------------------------------------------------------
# prepare —— 恢复缓存后让 make 认账
#   1) 先还原 build_dir 的 host 戳（旧 mtime）
#   2) 写 tmp/.build 后，把 staging_dir 下「非 target」stamp 与 .prepared
#      统一刷成当前时间（不推未来，避免 Clock skew）→ 比 tmp/.build 与刚
#      clone 的 tools/toolchain 源码新，make 不会误判要重编
#   ⚠ 不碰 staging_dir/target-*：那是固件包安装标记，target 侧本次可能
#     需要重编（配置/源码已变），不能伪装成已安装。
#   ⚠ 不创建 tools/stamp-compile / toolchain/stamp-compile 同名文件：
#     那是 make 变量，不是戳。
# ---------------------------------------------------------------
cmd_prepare() {
  [ -d "$OW" ] || { echo "::error::源码目录不存在: $OW"; exit 1; }
  cd "$OW" || exit 1
  [ -d staging_dir ] || { echo "::warning::staging_dir 不存在，跳过 prepare"; return 0; }

  thaw_host_stamps

  # 时间基准全部用「现在」，不要推到未来：
  #   - 之前 touch -d 'now + 6h' 会让每个子 make 报
  #     `info.mk has modification time ... in the future` + Clock skew detected。
  #   - 顺序：先写 tmp/.build，再把非 target 的 stamp/.prepared 刷成现在，
  #     保证 stamp 晚于 tmp/.build（stampfile 规则以 tmp/.build 为前置），
  #     也晚于刚 clone 的 tools/、toolchain/ 源码（clone 在 prepare 之前）。
  #   - .prepared 是 PrepareStaging 的完成标记，也要比 tmp/.build 新。
  mkdir -p tmp
  echo "1" > tmp/.build

  local nstamp=0 d f
  while IFS= read -r d; do
    [ -d "$d" ] || continue
    find "$d" -type f -exec touch -h {} + 2>/dev/null || true
    nstamp=$((nstamp + $(find "$d" -type f 2>/dev/null | wc -l)))
  done <<< "$(find staging_dir -type d -name stamp -not -path '*target*' 2>/dev/null)"

  for f in staging_dir/.prepared staging_dir/host/.prepared staging_dir/hostpkg/.prepared; do
    [ -e "$f" ] && touch -h "$f" 2>/dev/null || true
  done
  find staging_dir -maxdepth 1 -type d -exec touch {} + 2>/dev/null || true

  echo "已刷新非 target stamp ${nstamp} 个（刷成当前时间，不推未来）"
  echo "已写入 tmp/.build"

  host_self_check
}

# ---------------------------------------------------------------
# rollover —— 同前缀只留本次正式 key + 本次 dl_key，其余全删
#   -early 只在编译中途失败时有用；构建成功后正式 key 已写入，
#   早该清掉（占配额）。
#   必须等本次 key 真的在缓存里再删，否则可能把唯一一份删掉。
# ---------------------------------------------------------------
cmd_rollover() {
  local prefix="${PREFIX:-${CACHE_PREFIX:-}}"
  local key="${KEY:-${CACHE_KEY:-}}"
  local dl_key="${DL_KEY:-${CACHE_DL_KEY:-}}"
  local repo="${GITHUB_REPOSITORY:-}"

  [ -n "$prefix" ] || { echo "::warning::缺 PREFIX，跳过轮换"; exit 0; }
  [ -n "$repo" ] || { echo "::warning::缺 GITHUB_REPOSITORY，跳过轮换"; exit 0; }
  command -v gh >/dev/null 2>&1 || { echo "::warning::无 gh，跳过轮换"; exit 0; }

  if [ -z "$key" ]; then
    key=$(gh cache list -R "$repo" --key "${prefix}-tc-" --limit 200 \
            --json key,createdAt \
            --jq 'sort_by(.createdAt) | reverse
                  | ((map(select(.key | endswith("-early") | not)) | .[0])
                     // .[0]) | .key' 2>/dev/null || true)
    if [ -z "$key" ] || [ "$key" = "null" ]; then
      echo "${prefix}- 下没有任何工具链缓存，无需轮换"
      exit 0
    fi
    echo "未指定 KEY，保留最新一代: $key"
  fi

  if ! gh cache list -R "$repo" --key "$key" --limit 200 --json key \
        --jq '.[].key' 2>/dev/null | grep -qx "$key"; then
    echo "当前 key 尚不可用（save 可能还没落库），跳过本轮轮换"
    exit 0
  fi

  # dl：本次若没存（例如 toolchain-only 跳过了下载），保留最近一条现存 dl，
  # 避免误删上周的下载缓存。
  local keep_dl=""
  if [ -n "$dl_key" ] && gh cache list -R "$repo" --key "$dl_key" --limit 20 --json key \
       --jq '.[].key' 2>/dev/null | grep -qx "$dl_key"; then
    keep_dl="$dl_key"
  else
    keep_dl=$(gh cache list -R "$repo" --key "${prefix}-dl-" --limit 200 \
                --json key,createdAt \
                --jq 'sort_by(.createdAt) | reverse | .[0].key // empty' 2>/dev/null || true)
  fi

  local keep=" ${key} "
  [ -n "$keep_dl" ] && keep="${keep}${keep_dl} "
  echo "保留:${keep}"

  local deleted=0 failed=0
  while IFS=$'\t' read -r id k; do
    [ -n "${id:-}" ] || continue
    case "$keep" in *" $k "*) continue ;; esac
    echo "删除旧缓存: $k (id=$id)"
    if gh cache delete "$id" -R "$repo" 2>/dev/null; then
      deleted=$((deleted + 1))
    else
      failed=$((failed + 1))
      echo "::warning::删除失败 $k"
    fi
  done <<< "$(gh cache list -R "$repo" --key "${prefix}-" --limit 200 \
              --json id,key --jq '.[] | [.id,.key] | @tsv' 2>/dev/null || true)"

  echo "轮换完成：删除 ${deleted} 个，失败 ${failed} 个"
}

cmd_status() {
  cd "$OW" 2>/dev/null || { echo "::warning::无法进入 $OW"; exit 0; }
  echo "=== 缓存目录体积 ==="
  for d in .ccache staging_dir/host* staging_dir/tool* dl; do
    [ -e "$d" ] || continue
    printf '%-46s %s\n' "$d" "$(du -sh "$d" 2>/dev/null | cut -f1)"
  done
  echo "=== 工具链版本 ==="
  [ -x staging_dir/host/bin/gcc ] && echo "host gcc : $(staging_dir/host/bin/gcc --version 2>/dev/null | head -1)"
  local g
  for g in staging_dir/toolchain-*/bin/*-gcc; do
    [ -x "$g" ] && echo "cross gcc: $("$g" --version 2>/dev/null | head -1)  ($g)"
  done
  [ -x staging_dir/host/bin/go ] && echo "go       : $(staging_dir/host/bin/go version 2>/dev/null)"
  echo "=== 标记 ==="
  printf '%-20s %s\n' "tmp/.build" "$([ -e tmp/.build ] && echo 有 || echo 无)"
  printf '%-20s %s\n' "build_dir 戳镜像" \
    "$([ -d "$HOST_STAMP_MIRROR" ] && echo "$(find "$HOST_STAMP_MIRROR" -type f | wc -l) 个" || echo 无)"
  echo "=== 提交 ==="
  git rev-parse HEAD 2>/dev/null || echo "（非 git 仓库）"
}

case "$CMD" in
  key)      cmd_key ;;
  prepare)  cmd_prepare ;;
  freeze)   cmd_freeze ;;
  rollover) cmd_rollover ;;
  status)   cmd_status ;;
  *)
    echo "用法: $0 {key|prepare|freeze|rollover|status} <openwrt目录>" >&2
    exit 1
    ;;
esac
