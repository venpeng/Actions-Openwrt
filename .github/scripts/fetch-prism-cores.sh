#!/usr/bin/env bash
# =============================================================
# fetch-prism-cores.sh —— 在固件编译期把 Prism 的 mihomo + sing-box 内核
#                         （ZX279133 NPU 版 Release）打进源码树，随固件一起安装
#
# 用法: fetch-prism-cores.sh <openwrt源码目录> [github-output文件]
#
# 行为:
#   1) 查询 v62p7w24s9-pixel/mihomo-zte 与 sing-box-zte 的最新 Release
#      （与 prism 界面在线安装时用的是同一仓库、同一 arm64 资产）
#   2) 下载 linux-arm64 .gz，按 SHA256SUMS 校验后解压，检查 ELF 是 aarch64
#   3) 在 package/fxfall/prism-cores/ 生成一个最小 OpenWrt 包，安装到
#      /etc/prism/core/mihomo 与 /etc/prism/core/sing-box
#      （prism 的 resolve-core 会直接识别这两个路径，无需联网下载）
#   4) 若传入 github-output 文件，写入 mihomo_tag / singbox_tag 供 build-info 使用
#
# 环境变量:
#   GH_TOKEN          GitHub API 鉴权（workflow 里传 secrets.GITHUB_TOKEN，避免限流）
#   MIHOMO_REPO       默认 v62p7w24s9-pixel/mihomo-zte
#   SINGBOX_REPO      默认 v62p7w24s9-pixel/sing-box-zte
# =============================================================

set -euo pipefail

OW="${1:?usage: fetch-prism-cores.sh <openwrt-dir> [github-output-file]}"
OUT="${2:-}"

MIHOMO_REPO="${MIHOMO_REPO:-v62p7w24s9-pixel/mihomo-zte}"
SINGBOX_REPO="${SINGBOX_REPO:-v62p7w24s9-pixel/sing-box-zte}"

PKG_DIR="$OW/package/fxfall/prism-cores"
FILES_DIR="$PKG_DIR/files"

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

mkdir -p "$FILES_DIR"

API_HEADERS=(
  -H "Accept: application/vnd.github+json"
  -H "X-GitHub-Api-Version: 2022-11-28"
)
if [ -n "${GH_TOKEN:-}" ]; then
  API_HEADERS+=(-H "Authorization: Bearer ${GH_TOKEN}")
fi

log() { echo "  [prism-cores] $*"; }
die() { echo "::error::$*" >&2; exit 1; }

# 选资产：与 prism-ctl 的 pick_arm64_asset_url 规则保持一致
pick_asset() {
  local type="$1" json="$2"
  python3 - "$type" "$json" <<'PY'
import json, re, sys

core_type, path = sys.argv[1], sys.argv[2]
with open(path, "r", encoding="utf-8") as f:
    data = json.load(f)

tag = data.get("tag_name", "")
assets = data.get("assets") or []
urls = [(a.get("name", ""), a.get("browser_download_url", "")) for a in assets]

if core_type == "mihomo":
    pfx = r"/(mihomo|clash)[^/]*"
else:
    pfx = r"/(sing-box|singbox)[^/]*"

def match(pattern, flags=re.I):
    return [u for n, u in urls if re.search(pattern, u, flags)]

candidates = []
for pattern in (
    rf"{pfx}linux-arm64.*\.gz$",
    rf"{pfx}linux-arm64.*\.tar\.gz$",
    rf"{pfx}linux-arm64.*\.(gz|zip)$",
):
    found = [
        u for u in match(pattern)
        if not re.search(r"\.tar\.gz$", u, re.I) or "tar.gz" in pattern
    ]
    found = [u for u in found if "compatible" not in u.lower()]
    if found:
        candidates = found
        break

if not candidates:
    candidates = [
        u for u in match(r"linux-arm64")
        if not re.search(r"\.(sha256|md5|txt|deb|rpm|pkg|sig|asc)$", u, re.I)
    ]

sha_url = ""
for n, u in urls:
    if re.fullmatch(r"(?i)(sha256sums|sha256sums\.txt)", n.strip()):
        sha_url = u
        break

print(tag)
print(candidates[0] if candidates else "")
print(sha_url)
PY
}

fetch_core() {
  local type="$1" repo="$2" dest_name="$3"
  local json="$TMP_DIR/${type}.json"
  local meta tag asset_url sha_url asset_name file expected actual cand

  log "查询 ${repo} 最新 Release ..."
  curl -fsSL --retry 3 --retry-delay 5 --connect-timeout 20 --max-time 120 \
    "${API_HEADERS[@]}" "https://api.github.com/repos/${repo}/releases/latest" -o "$json" \
    || die "无法获取 ${repo} 的 Release 信息"

  meta="$(pick_asset "$type" "$json")"
  tag="$(printf '%s\n' "$meta" | sed -n '1p')"
  asset_url="$(printf '%s\n' "$meta" | sed -n '2p')"
  sha_url="$(printf '%s\n' "$meta" | sed -n '3p')"
  [ -n "$tag" ] || die "${repo}: 未取到 tag"
  [ -n "$asset_url" ] || die "${repo}: 最新 Release 中没有 linux-arm64 资产"

  asset_name="${asset_url##*/}"
  file="$TMP_DIR/$asset_name"
  log "${type}: ${tag} -> ${asset_name}"
  curl -fsSL --retry 3 --retry-delay 5 --connect-timeout 20 --max-time 300 \
    "$asset_url" -o "$file" || die "下载失败: ${asset_url}"

  # 与 prism 在线安装相同的 SHA256SUMS 校验
  if [ -n "$sha_url" ]; then
    if curl -fsSL --retry 3 --retry-delay 5 --max-time 60 "$sha_url" -o "$TMP_DIR/${type}.SHA256SUMS"; then
      expected="$(awk -v f="$asset_name" '{
        h = tolower($1); n = $2;
        sub(/^\*/, "", n); sub(/^\.\//, "", n);
        if (h ~ /^[0-9a-f]{64}$/ && n == f) { print h; exit }
      }' "$TMP_DIR/${type}.SHA256SUMS")"
      if [ -n "$expected" ]; then
        # 某些环境（Git Bash / 文件名含特殊字符）的 sha256sum 会在哈希前加 "\" 转义，统一剥掉
        actual="$(sha256sum "$file" | awk '{print tolower($1)}' | sed 's/^\\//')"
        [ "$actual" = "$expected" ] || die "${asset_name} SHA-256 不匹配（期望 ${expected}，实际 ${actual}）"
        log "${type}: SHA256SUMS 校验通过"
      else
        log "warning: SHA256SUMS 里没有 ${asset_name} 的条目，跳过校验"
      fi
    else
      log "warning: 下载 SHA256SUMS 失败，跳过校验"
    fi
  fi

  # 解出原始 ELF（Release 资产是 .gz 包着裸 ELF；也兼容 tar.gz / zip）
  local raw="$TMP_DIR/${type}.raw"
  case "$asset_name" in
    *.tar.gz)
      mkdir -p "$TMP_DIR/${type}.ext"
      tar -xzf "$file" -C "$TMP_DIR/${type}.ext"
      cand="$(find "$TMP_DIR/${type}.ext" -type f -size +1M -print | while IFS= read -r f; do
        [ "$(head -c 4 "$f" | od -An -tx1 | tr -d ' \n')" = "7f454c46" ] && { printf '%s\n' "$f"; break; }
      done)"
      [ -n "$cand" ] || die "${asset_name}: tar.gz 里找不到 ELF"
      cp -f "$cand" "$raw"
      ;;
    *.gz)
      gzip -dc "$file" > "$raw" || die "${asset_name}: gzip 解压失败"
      ;;
    *.zip)
      mkdir -p "$TMP_DIR/${type}.ext"
      unzip -qo "$file" -d "$TMP_DIR/${type}.ext" || die "${asset_name}: zip 解压失败"
      cand="$(find "$TMP_DIR/${type}.ext" -type f -size +1M -print | while IFS= read -r f; do
        [ "$(head -c 4 "$f" | od -An -tx1 | tr -d ' \n')" = "7f454c46" ] && { printf '%s\n' "$f"; break; }
      done)"
      [ -n "$cand" ] || die "${asset_name}: zip 里找不到 ELF"
      cp -f "$cand" "$raw"
      ;;
    *)
      cp -f "$file" "$raw"
      ;;
  esac

  # 校验 ELF 是 64 位小端 aarch64
  python3 - "$raw" <<'PY' || die "${type}: 解出的文件不是 aarch64 ELF"
import sys
p = sys.argv[1]
with open(p, "rb") as f:
    d = f.read(20)
if len(d) < 20 or d[:4] != b"\x7fELF":
    sys.exit("not an ELF file")
if d[4] != 2 or d[5] != 1:
    sys.exit("not a 64-bit little-endian ELF")
machine = int.from_bytes(d[18:20], "little")
if machine != 183:
    sys.exit(f"not aarch64 (e_machine={machine})")
PY

  install -m 0755 "$raw" "$FILES_DIR/$dest_name"
  log "${type}: 已解压为 ${dest_name}（$(du -h "$FILES_DIR/$dest_name" | awk '{print $1}')）"

  case "$type" in
    mihomo) MIHOMO_TAG="$tag" ;;
    singbox) SINGBOX_TAG="$tag" ;;
  esac
}

MIHOMO_TAG=""
SINGBOX_TAG=""

fetch_core mihomo "$MIHOMO_REPO" mihomo
fetch_core singbox "$SINGBOX_REPO" sing-box

# 生成最小 OpenWrt 包：由 luci-app-prism 拉起，安装到 /etc/prism/core/
cat > "$PKG_DIR/Makefile" <<'EOF'
include $(TOPDIR)/rules.mk

PKG_NAME:=prism-cores
PKG_VERSION:=1.0
PKG_RELEASE:=1
PKG_LICENSE:=MIT

include $(INCLUDE_DIR)/package.mk

define Package/prism-cores
  SECTION:=net
  CATEGORY:=Network
  TITLE:=Prebundled Mihomo + sing-box cores for Prism
  DEPENDS:=+luci-app-prism
endef

define Package/prism-cores/description
  Prebundled ZX279133 NPU-enabled Mihomo and sing-box cores for luci-app-prism,
  installed at /etc/prism/core/ so the router does not need to download them online.
endef

define Build/Prepare
	mkdir -p $(PKG_BUILD_DIR)
endef

define Build/Compile
endef

define Package/prism-cores/install
	$(INSTALL_DIR) $(1)/etc/prism/core
	$(INSTALL_BIN) ./files/mihomo $(1)/etc/prism/core/mihomo
	$(INSTALL_BIN) ./files/sing-box $(1)/etc/prism/core/sing-box
endef

$(eval $(call BuildPackage,prism-cores))
EOF

if [ -n "$OUT" ]; then
  {
    echo "mihomo_tag=${MIHOMO_TAG}"
    echo "singbox_tag=${SINGBOX_TAG}"
  } >> "$OUT"
fi

log "完成: mihomo ${MIHOMO_TAG} / sing-box ${SINGBOX_TAG} -> ${PKG_DIR}"
