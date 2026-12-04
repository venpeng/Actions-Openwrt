#!/bin/bash
# ================================================================
# diy-part1.sh —— 源码树定制（feeds 安装之后、加载 .config 之前）
# 运行目录：OpenWrt 源码根（$BUILD_ROOT/openwrt）
#
# 单机型版（PT1500-H01）：上游对这块板子的支持是完整的
#   target/linux/rtl9617c/image/Makefile  有 youhua_pt1500_h01_2p5g
#   target/linux/rtl9617c/dts/            有 rtl9617c-pt1500-h01-2p5g.dts
#   base-files/lib/upgrade/platform.sh    有 youhua,pt1500-h01-2p5g
#   base-files/etc/board.d/{01_leds,02_network} 有 H10 case
# 所以这里不再注入任何 DTS / Device / 驱动 / 内核 patch，
# 只处理 feeds 里两个会让 make defconfig 失败的递归依赖。
# ================================================================
set -euo pipefail

WRT="${WRT:-$PWD}"

echo "=========================================="
echo "diy-part1: feeds 去环（PT1500-H01 单机型，无板级注入）"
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

# ---- DTS 自洽补丁：给 /chosen 补 root= 与 u-boot,version ----
# 上游 H10 DTS 的 bootargs 没有 root=，靠 bootloader 注入；但真机验证表明
# rtl9617c 的 U-Boot 不带 rootdisk/fitblk 逻辑，固件必须自洽：
#   * root=/dev/fit0 rootwait —— 内核挂根，缺了直接 panic
#   * u-boot,version          —— 内核 fitblk_init 的门闩，缺了它静默 return 0，
#                                不注册 /dev/fit0（块设备名来自 FIT_DEVICE_PREFIX "fit"）
# 根盘节点上游已有（ubi-volume-fit, volname="fit"），只需补这两项。
python3 - "$WRT" <<'PY'
import pathlib, re, sys

p = pathlib.Path(sys.argv[1]) / 'target/linux/rtl9617c/dts/rtl9617c-pt1500-h01-2p5g.dts'
if not p.exists():
    sys.exit('ERROR: 找不到 %s（上游 DTS 改名了？）' % p)
text = p.read_text(encoding='utf-8')
changed = []

# H01 的 DTS 是极简版：只有 model / compatible / &fxs，bootargs 与根盘节点
# 都在共用的 rtl9617c-pt1500.dtsi 里。DTS 与 dtsi 的 / { } 会合并，同名节点
# 以后者为准，所以在 DTS 里写一份 chosen 就能覆盖 dtsi 的 bootargs。
if not re.search(r'bootargs\s*=', text):
    # DTS 规范：同一节点内属性必须写在子节点之前。若把 chosen 插在 / { 的开头，
    # 后面的 model / compatible 就成了「子节点之后的属性」，dtc 直接报
    # "Properties must precede subnodes"。所以定位根节点的闭合括号，插在其前。
    i = text.find('/ {')
    if i < 0:
        sys.exit('ERROR: %s 里找不到根节点 / { }' % p)
    depth, close = 0, -1
    for j in range(i, len(text)):
        if text[j] == '{':
            depth += 1
        elif text[j] == '}':
            depth -= 1
            if depth == 0:
                close = j
                break
    if close < 0:
        sys.exit('ERROR: %s 的根节点没有闭合' % p)
    ins = ('\n\tchosen {\n'
           '\t\t/* fitblk 驱动用 u-boot,version 当门闩；值本身不参与判断。 */\n'
           '\t\tu-boot,version = "2025.01";\n'
           '\t\t/* 固件必须自洽：dtsi 里的 bootargs 没有 root=，靠 bootloader 注入会挂根失败。 */\n'
           '\t\tbootargs = "earlycon console=ttyS0,115200n8 loglevel=7 clk_ignore_unused '
           'root=/dev/fit0 rootwait rootfstype=squashfs";\n'
           '\t};\n\n')
    text = text[:close] + ins + text[close:]
    changed.append('注入 chosen（bootargs + u-boot,version）')
else:
    # 已有 bootargs：补齐缺的 root 参数
    m = re.search(r'(bootargs\s*=\s*")([^"]*)(")', text)
    args = m.group(2)
    need = [x for x in ('root=/dev/fit0', 'rootwait', 'rootfstype=squashfs') if x not in args]
    if need:
        text = text[:m.start(2)] + (args + ' ' + ' '.join(need)).strip() + text[m.end(2):]
        changed.append('bootargs += ' + ' '.join(need))

# chosen 里补 u-boot,version（前面注入整块时已包含，这里是幂等兜底）
if 'u-boot,version' not in text:
    m = re.search(r'chosen\s*\{', text)
    if not m:
        sys.exit('ERROR: %s 里找不到 chosen' % p)
    ins = ('\n\t\t/* fitblk 驱动用 u-boot,version 当门闩；值本身不参与判断。 */'
           '\n\t\tu-boot,version = "2025.01";')
    text = text[:m.end()] + ins + text[m.end():]
    changed.append('u-boot,version')

if changed:
    p.write_text(text, encoding='utf-8', newline='\n')
    print('  DTS 自洽补丁: ' + ', '.join(changed))
else:
    print('  DTS 自洽补丁: 已就位（幂等跳过）')
PY
echo "✅ H01 DTS: chosen 已覆盖（root=/dev/fit0 rootwait + u-boot,version）"

echo "🎉 diy-part1.sh 完成"
