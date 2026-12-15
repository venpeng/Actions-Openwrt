# PT1500-H01（RTL9617C OpenWrt）云编译

友华 **PT1500-H01**（Realtek **RTL9617C**，2.5G PON，无 WiFi / 无 USB）的 OpenWrt 固件云编译。

本目录结构、workflow、diy 脚本与缓存策略整体照搬上游
[`dhxdltx/Actions-OpenWrt-RTL9617C`](https://github.com/dhxdltx/Actions-OpenWrt-RTL9617C)，
只保留 PT1500-H01 需要的附加插件组合；旧版自研 preflight / FIT 校验 / 自定义 uci-defaults 与状态页覆盖层已移除。

## 源码与产物

| 项目 | 值 |
|---|---|
| 默认源码 | [`crysister/rtl9617c-immortalwrt`](https://github.com/crysister/rtl9617c-immortalwrt) `master` |
| 备用源码 | `lyq1996/rtl9617c-openwrt` `refactor`（workflow `source` 下拉可切） |
| 默认 profile | `youhua_pt1500_h01_2p5g`（`rtl9617c/generic`） |
| 产物 | `*-squashfs-sysupgrade.itb`（FIT ABI + squashfs + UBI，`root=/dev/fit0`）；`reuse` 工具链缓存后约 1 小时 |

H01 的默认 `DEVICE_PACKAGES`（`omcproxy`、`rtl9617c-pon-control`、`rtl9617c-pe-offload`）由上游
`target/linux/rtl9617c/image/Makefile` 通过 `PER_DEVICE_ROOTFS=y` 自动并入，配置里不重复列出。

## Workflows

| Workflow | 作用 |
|---|---|
| `.github/workflows/build-pt1500-h01.yml` | 固件构建：拉源码 → diy-part1 → feeds → 载入配置 → 锁定机型/defconfig → 校验关键包 → 工具链/下载缓存 → 编译 → 发布 Release |
| `.github/workflows/build-pt1500-h01-toolchain.yml` | 单独编译并缓存工具链（约 20~40 分钟），固件构建命中后跳过 tools + toolchain 编译 |
| `.github/workflows/update-checker-pt1500-h01.yml` | 每 6 小时检查 `crysister/rtl9617c-immortalwrt@master` 新提交并发提醒（不自动构建） |

`build-pt1500-h01.yml` 主要输入：

| 输入 | 默认 | 说明 |
|---|---|---|
| `source` | `crysister/rtl9617c-immortalwrt` | 编译源码仓库；可选 `lyq1996/rtl9617c-openwrt` / `fork` |
| `branch` | `auto` | `auto` 按 source 匹配：crysister→`master`，lyq1996→`refactor`；可手填分支/tag/SHA |
| `soc` | `rtl9617c` | 固定 |
| `profile` | `youhua_pt1500_h01_2p5g` | 支持上游全部机型 profile，默认 H01 |
| `profile_custom` | 空 | 填写后覆盖 `profile` |
| `config_file` | `auto` | 自动读取 `configs/rtl9617c.config`（并叠加 `configs/release.config`） |
| `upload_release` | `true` | 发布到 Release |
| `reuse_toolchain` | `true` | 命中工具链缓存则跳过 tools + toolchain 编译 |

## 附加插件（`configs/rtl9617c.config`）

按指定清单保留；上游配置里已默认选中的原生套件（`luci-app-rtl9617c-pon` / `-pe` / `-qos-v2` /
`-iptv-v2` / `-status-temp`、`luci-app-homeproxy`、`luci-app-upnp`、`luci-theme-argon` 等）不重复添加：

- Extra packages：`autocore`、`automount`、`cpufreq`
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

`diy-part2.sh` 只做两件事：

- 首启 `/etc/config/system` 时区改为 `Asia/Shanghai`（`CST-8`）
- 校验 `files/www/iptv.m3u8` 已随 `files/` 带入 rootfs（访问 `http://192.168.1.1/iptv.m3u8`）

LAN 地址、主机名、主题（上游默认 argon）与固件版本信息保持上游默认。

## 缓存

- 工具链缓存：`toolchain-v3-<指纹>`，缓存 `staging_dir/host`、`staging_dir/toolchain-*`、
  `build_dir/toolchain-*`、`build_dir/host`；命中后把戳记推到未来 6 小时避免重编。
- 下载缓存：`dl-<生效配置哈希>`，只对 `.config` 非注释行排序哈希，减少 feeds 增删导致的失效。
- 指纹由 `devices/pt1500-h01/.github/scripts/toolchain-fingerprint.sh` 统一计算。

## 目录结构

```
devices/pt1500-h01/
├── .config                                   # 与 configs/rtl9617c.config 同步的兜底配置
├── .github/
│   ├── actions/build-env/action.yml          # 宿主编译环境准备（Rust / clang / lld / 时区 / /workdir）
│   ├── required-packages.txt                 # defconfig 后必选与禁装包清单
│   └── scripts/toolchain-fingerprint.sh      # 工具链指纹算法
├── configs/
│   ├── rtl9617c.config                       # 平台套件 + 中文 LuCI + 指定附加插件
│   └── release.config                        # 额外网络增强包（自动叠加）
├── diy-part1.sh                              # feeds update 前：conntrack 修正 + homeproxy 兼容克隆
├── diy-part2.sh                              # 配置加载后：时区 + IPTV 列表校验
├── files/www/iptv.m3u8                       # 默认 IPTV 列表
└── README.md
```

## 上游参考

- [`dhxdltx/Actions-OpenWrt-RTL9617C`](https://github.com/dhxdltx/Actions-OpenWrt-RTL9617C) —— 本目录 workflow / diy / 配置结构来源
- [`crysister/rtl9617c-immortalwrt`](https://github.com/crysister/rtl9617c-immortalwrt) —— 默认源码（ImmortalWrt + Linux 6.18 + `rtl9617c-packages` / `rtl9617c_toys`）
- [`P3TERX/Actions-OpenWrt`](https://github.com/P3TERX/Actions-OpenWrt) —— Actions 模板
