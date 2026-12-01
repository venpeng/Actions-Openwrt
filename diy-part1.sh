#!/bin/bash
# ================================================================
# diy-part1.sh —— 源码树定制（feeds 安装之后、加载 .config 之前）
# 运行目录：OpenWrt 源码根（$BUILD_ROOT/openwrt）
#
# 单机型版（PT1500-H10）：上游对这块板子的支持是完整的
#   target/linux/rtl9617c/image/Makefile  有 youhua_pt1500_h10_2p5g
#   target/linux/rtl9617c/dts/            有 rtl9617c-pt1500-h10-2p5g.dts
#   base-files/lib/upgrade/platform.sh    有 youhua,pt1500-h10-2p5g
#   base-files/etc/board.d/{01_leds,02_network} 有 H10 case
# 所以这里不再注入任何 DTS / Device / 驱动 / 内核 patch，
# 只处理 feeds 里两个会让 make defconfig 失败的递归依赖。
# ================================================================
set -euo pipefail

WRT="${WRT:-$PWD}"

echo "=========================================="
echo "diy-part1: feeds 去环（PT1500-H10 单机型，无板级注入）"
echo "  wrt = $WRT"
echo "=========================================="

test -f "$WRT/package/base-files/files/bin/config_generate" \
  || { echo "ERROR: $WRT 不是 OpenWrt 源码根" >&2; exit 1; }

# ---- Kconfig 去环：就地修补 Config.in，绝不删文件 ----
# 新上游 feeds 有两处与本机型无关、却会让 make defconfig 失败的递归依赖：
#   video/qt5base: choice(depends on PACKAGE_qt5base-gui)
#                  <- PACKAGE_qt5base-gui depends on BUILD_qt5base-gui_OPENGL_OPENGLES2
#                  <- 该 choice
#   packages/fwknop: PACKAGE_fwknopd <- selected by PACKAGE_luci-app-fwknopd
#                    <- depends on FWKNOPD_GPG <- depends on PACKAGE_fwknopd
# ⚠️ 不能删 Config.in：`tmp/.config-package.in` 会残留 source 行，kconfig 直接
#    "glob failed: No files found ..." 让 defconfig 退出 2（2026-12-01 实测）。
#    只摘掉成环的那一行 depends on，符号全部保留，luci 的引用仍是合法依赖。
if [ -f "$WRT/feeds.conf" ]; then
  sed -i '/^src-git video[[:space:]]/d' "$WRT/feeds.conf"
  echo "feeds.conf: 已移除 video feed 声明（不编 qt5）"
fi
python3 - "$WRT" <<'PY'
import pathlib, sys

wrt = pathlib.Path(sys.argv[1])

def write(p, text):
    with open(p, 'w', encoding='utf-8', newline='\n') as f:
        f.write(text)

def report(action, p):
    print('  feeds 去环: %s %s' % (action, p.relative_to(wrt)))

# 1) fwknop：菜单级 depends on PACKAGE_fwknopd 是环的起点，其它内容原样保留。
p = wrt / 'feeds/packages/net/fwknop/Config.in'
dep = '\tdepends on PACKAGE_fwknopd || PACKAGE_fwknop\n'
fallback = (
    '#fwknop config\n'
    'menu "Configuration"\n\n'
    'config FWKNOPD_GPG\n'
    '\tbool "Enable GPG support"\n'
    '\tselect PACKAGE_gnupg2\n'
    '\tdefault n\n\n'
    'config FWKNOPD_NFQ_CAPTURE\n'
    '\tbool "Enable netfilter_queue capture support (disables libpcap support)"\n'
    '\tselect PACKAGE_iptables-mod-nfqueue\n'
    '\tdefault n\n\n'
    'endmenu\n'
)
if p.exists():
    text = p.read_text(encoding='utf-8', errors='replace')
    if dep in text:
        write(p, text.replace(dep, '', 1))
        report('移除菜单依赖', p)
    else:
        report('已去环（幂等跳过）', p)
else:
    p.parent.mkdir(parents=True, exist_ok=True)
    write(p, fallback)
    report('重建去环版本', p)

# 2) video/qt5base：只去掉 choice 块里的 depends on PACKAGE_qt5base-gui；
#    文件里另外 4 处同名 depends 是普通依赖，不能动。
root = wrt / 'feeds/video'
if root.is_dir():
    for p in root.rglob('Config.in'):
        text = p.read_text(encoding='utf-8', errors='replace')
        if 'BUILD_qt5base-gui_OPENGL_OPENGLES2' not in text \
           or 'depends on PACKAGE_qt5base-gui' not in text:
            continue
        out, inside, removed = [], False, 0
        for line in text.splitlines(keepends=True):
            s = line.strip()
            if s == 'choice' or s.startswith('choice '):
                inside = True
            elif s == 'endchoice':
                inside = False
            if inside and s == 'depends on PACKAGE_qt5base-gui':
                removed += 1
                continue
            out.append(line)
        if removed:
            write(p, ''.join(out))
            report('移除 choice 依赖', p)
        else:
            report('已去环（幂等跳过）', p)
PY
echo "feeds 去环完成：Config.in 全部保留（避免 source glob failed）"

echo "🎉 diy-part1.sh 完成"
