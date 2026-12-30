# PT1500-H01（RTL9617C OpenWrt）云编译

友华 **PT1500-H01**（Realtek **RTL9617C**，2.5G PON，无 WiFi / 无 USB）的 OpenWrt 固件云编译。

本目录结构、workflow、diy 脚本与缓存策略整体照搬上游
[`HOT-POT1/RTL9617C-Build`](https://github.com/HOT-POT1/RTL9617C-Build)，
只保留 PT1500-H01 需要的附加插件组合；旧版自研 preflight / FIT 校验 / 自定义 uci-defaults 与状态页覆盖层已移除。

## 源码与产物

| 项目 | 值 |
|---|---|
| 源码（固定） | [`crysister/rtl9617c-immortalwrt`](https://github.com/crysister/rtl9617c-immortalwrt) `master` |
| 固定 profile | `youhua_pt1500_h01_2p5g`（`taurus/generic`，PT1500-H01；上游 2026-12-22 把 target `rtl9617c` 改名 `taurus`） |
| 产物 | `*-squashfs-sysupgrade.itb`（FIT ABI + squashfs + UBI，`root=/dev/fit0`）；Artifact / Release 同时附带 `config-rtl9617c-youhua_pt1500_h01_2p5g-<日期>.config`（本次实际生效的完整 `.config`）；`reuse` 工具链缓存后约 1 小时 |

H01 的默认 `DEVICE_PACKAGES`（`omcproxy`、`rtl9617c-pon-control`、`rtl9617c-pe-offload`）由上游
`target/linux/taurus/image/Makefile` 通过 `PER_DEVICE_ROOTFS=y` 自动并入，配置里不重复列出。

## Workflows

| Workflow | 作用 |
|---|---|
| `.github/workflows/build-pt1500-h01.yml` | 固件构建：拉源码 → diy-part1 → feeds → 载入配置 → 锁定机型/defconfig → 校验关键包 → 工具链/下载缓存 → 编译 → 发布 Release |

`build-pt1500-h01.yml` 主要输入（源码固定 `crysister/rtl9617c-immortalwrt`，机型固定 `youhua_pt1500_h01_2p5g`，不再提供 source / profile 下拉）：

| 输入 | 默认 | 说明 |
|---|---|---|
| `scope` | `firmware` | 默认完整固件；`toolchain-only` 只编译 tools + 工具链并保存缓存，不编固件（固件编译总超时时先跑它预热） |
| `branch` | `master` | 源码分支；`auto` 等同 `master`；可手填分支/tag/SHA |
| `upload_release` | `true` | 发布到 Release |
| `reuse_toolchain` | `true` | 命中工具链缓存则跳过 tools + toolchain 编译 |

配置固定读取 `config/rtl9617c.config`（并叠加 `config/release.config`）。
工具链不单独跑 workflow：缓存未命中时在固件构建里一起编（tools + toolchain），编完立刻存 `-early` 快照，编译成功后存正式 key；之后同一提交/前缀可直接命中跳过。

## 附加插件（`config/rtl9617c.config`）

按指定清单保留；上游配置里已默认选中的原生套件（`luci-app-rtl9617c-pon` / `-pe` / `-qos-v2` /
`-iptv-v2` / `-status-temp`、`luci-app-homeproxy`、`luci-app-upnp`、`luci-theme-argon` 等）不重复添加：

- Extra packages：`autocore`、`automount`、`cpufreq`
- QoS v2 硬件 DPI：`kmod-rtl9617c-dpi`、`luci-app-rtl9617c-qos-v2_WITH_DPI`
- 应用：`luci-app-autoreboot`、`luci-app-cpufreq`、`luci-app-ddns`（含 `ddns-scripts-cloudflare`）、
  `luci-app-homeproxy`（`sing-box-tiny`）、`luci-app-rtl9617c-iptv-v2`、`luci-app-rtl9617c-pe`、
  `luci-app-rtl9617c-pon`、`luci-app-rtl9617c-qos-v2`、`luci-app-rtl9617c-status-temp`、
  `luci-app-rtp2httpd`（`rtp2httpd`）、`luci-app-ttyd`（`ttyd`）、`luci-app-upnp`、
  `luci-app-wechatpush`、`luci-app-wol`（`etherwake`）
- 主题：`luci-theme-argon`、`luci-theme-bootstrap`

上游 for-zhangbin 的 frpc / zerotier / gecoosac / filebrowser / FTTR / FXS / IPK 安装器 / squishybird
均未选入；`diy-part1.sh` 只保留上游的 `conntrack-tools` 修正与 homeproxy 兼容克隆逻辑
（默认 crysister feeds 自带 `immortalwrt/luci`，会自动跳过 clone）。

## 默认值

`diy-part2.sh` 做三件事：

- 首启 `/etc/config/system` 时区改为 `Asia/Shanghai`（`CST-8`）
- 校验 `files/www/iptv.m3u8` 已随 `files/`（workflow 用 `cp -a` 合并进源码树自带的 `openwrt/files`）带入 rootfs（访问 `http://192.168.1.1/iptv.m3u8`）
- 构建兼容补丁（幂等，与上游同步）：Rust 1.96.1 `Host/Compile` 的 `x.py dist` 补 `--set=llvm.download-ci-llvm=false`（避免下载已清理的 CI LLVM 产物 404）；`rtl9617c-wfo` 固件 CFLAGS 补 `-fno-jump-tables`（适配 clang≥19 的 Taroko PE ISA 校验）

LAN 地址、主机名、主题（上游默认 argon）与固件版本信息保持上游默认。

宿主环境由 `scripts/build-env/action.yml` 准备：在 apt 操作前停用/卸载 snapd + firefox（避免 snap 安装卡 30 分钟），并补齐 `zstd`、`jq`、`fakeroot`、`quilt`、`re2c`、`lib32gcc-s1` 等宿主依赖。

## 缓存

全部机型统一使用仓库根 `.github/scripts/openwrt-cache.sh`（key = `wrt-pt1500-h01-<源码>-<分支>`）：

- 工具链：`<前缀>-tc-<上游完整提交号>`（`-early` 为工具链编完的早期快照）；`restore-keys: <前缀>-tc-`
- 下载：`<前缀>-dl-<ISO 年周号>`，同周共享
- 路径：`staging_dir/host*` + `staging_dir/tool*` + `.ccache`；`build_dir` 不进缓存，host 包戳由 `freeze/thaw` 存到 `staging_dir/host/.builddir-stamps`
- 工具链 Builder workflow 与固件构建共用同一份脚本与 key，能直接命中
- 构建成功后 `cache-rollover` 只留本次工具链缓存 + 本周 dl

## 目录结构

```
devices/pt1500-h01/
├── config/
│   ├── rtl9617c.config                       # 平台套件 + 中文 LuCI + 指定附加插件
│   ├── release.config                        # 额外网络增强包（自动叠加）
│   └── required-packages.txt                 # defconfig 后必选与禁装包清单
├── scripts/
│   ├── diy-part1.sh                          # feeds update 前：conntrack 修正 + homeproxy 兼容克隆
│   ├── diy-part2.sh                          # 配置加载后：时区 + IPTV 列表校验 + 构建兼容补丁
│   └── build-env/action.yml                  # 宿主编译环境准备（Rust / clang / lld / 时区 / /workdir）
├── files/www/iptv.m3u8                       # 默认 IPTV 列表
└── README.md
```

## 上游参考

- [`HOT-POT1/RTL9617C-Build`](https://github.com/HOT-POT1/RTL9617C-Build) —— 本目录 workflow / diy / 配置结构来源
- [`crysister/rtl9617c-immortalwrt`](https://github.com/crysister/rtl9617c-immortalwrt) —— 默认源码（ImmortalWrt + Linux 6.18 + `rtl9617c-packages` / `rtl9617c_toys`）
- [`P3TERX/Actions-OpenWrt`](https://github.com/P3TERX/Actions-OpenWrt) —— Actions 模板
