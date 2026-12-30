# Actions-OpenWrt 多机型编译仓库

一个仓库、一套目录约定，同时维护多台设备的 OpenWrt/ImmortalWrt 固件云编译。每个机型有独立的源码、配置、脚本和缓存命名空间，改动其中一台不会影响其他机型。

产物发布到各自 `Release`（滚动覆盖），同时保留 `Artifacts`（30 天）。

---

## 支持机型

| 机型 | 源码 | 产物 | Workflow |
|---|---|---|---|
| **锐捷 X60 / X60 Pro**（padavanonly） | `padavanonly/mt7986` | `sysupgrade.bin` | `build-x60.yml` |
| **锐捷 X60 / X60 Pro**（yuzhii0718） | `yuzhii0718/mt7986` | `sysupgrade.bin` | `build-x60.yml` |
| **ASUS ACRH17**（24.10） | ImmortalWrt `24.10` | `sysupgrade.bin` | `build-acrh17-2410.yml` |
| **ASUS ACRH17**（23.05） | ImmortalWrt `23.05` | `sysupgrade.bin` | `build-acrh17-2305.yml` |
| **ZTE F7005MV3** | ZWRT（中兴 ZX279133） | `squashfs-sysupgrade.bin` | `build-f7005mv3.yml` |
| **Skyworth SK-D840N**（移动版） | ZWRT（创维 ZX279133） | `squashfs-sysupgrade.bin` | `build-d840n.yml` |
| **友华 PT1500-H01** | rtl9617c-immortalwrt（Realtek RTL9617C） | `squashfs-sysupgrade.itb` | `build-pt1500-h01.yml` |
| **Nokia XG-040G-MD**（XG-PON ONU） | PonWrt（Airoha AN7581） | `squashfs-sysupgrade.itb` | `build-040g-md.yml` |

> 两种产物格式不要混：`rtl9617c` 平台（PT1500 / PT1570）是 FIT 镜像 `.itb`，
> 由 U-Boot 写 `fit` 卷；`zx279133` 平台（F7005MV3 / SK-D840N）是 UBI/squashfs 布局的 `.bin`，
> 完整文件名如 `immortalwrt-zte-zx279133-zte_f7005mv3-squashfs-sysupgrade.bin` /
> `immortalwrt-zte-zx279133-skyworth_sk-d840n-squashfs-sysupgrade.bin`。

`build-pt1500-h01.yml` 固定源码 `crysister/rtl9617c-immortalwrt`、固定机型 `youhua_pt1500_h01_2p5g`（PT1500-H01），不再提供 `source` / `profile` 下拉。

Nokia XG-040G-MD 部分是迁入的定制层（原 `Actions-Ponwrt` 仓库），源码为 `pbs05/ponwrt`，
固定机型 `nokia_xg-040g-md-ubi`（目录 `devices/xg-040g-md/`），详见 `devices/xg-040g-md/README.md`。

> **Nokia XG-040G-MD 上游参考仓库**：[qwe-qaq/Actions-OpenWrt-AN758X](https://github.com/qwe-qaq/Actions-OpenWrt-AN758X)
> —— 本仓库 `devices/xg-040g-md/` 的 workflow 结构、缓存策略与板级适配思路参考该仓库；
> 源码指向上游 `pbs05/ponwrt`。

> **PT1500-H01 上游参考仓库**：[HOT-POT1/RTL9617C-Build](https://github.com/HOT-POT1/RTL9617C-Build)
> —— `devices/pt1500-h01/` 的 workflow、diy 脚本、配置与缓存策略整体照搬该仓库，
> 默认源码指向 `crysister/rtl9617c-immortalwrt@master`，附加插件按本机型清单精简。

`yuzhii0718` 与 `padavanonly` 是**同一批机型的两份源码**（同一机型目录 `devices/x60/` 下的两个变体子目录，各自一套配置与脚本），由 `build-x60.yml` 的 `source` 下拉切换。

同理，`acrh17` 同一机型按源码版本分为 `devices/acrh17/24.10/` 与 `devices/acrh17/23.05/` 两个变体子目录，分别对应 `build-acrh17-2410.yml` 与 `build-acrh17-2305.yml`。

---

## 目录结构

```
.
├── .github/workflows/
│   ├── build-x60.yml          锐捷 X60 / X60 Pro（两套源码）
│   ├── build-acrh17-2410.yml   ASUS ACRH17（24.10）
│   ├── build-acrh17-2305.yml   ASUS ACRH17（23.05：401 内核补丁 + sing-box 1.12.25）
│   ├── build-f7005mv3.yml        ZTE F7005MV3
│   ├── build-d840n.yml           Skyworth SK-D840N（ZX279133）
│   ├── build-pt1500-h01.yml      友华 PT1500-H01（2.5G PON）
│   ├── build-040g-md.yml          Nokia XG-040G-MD（Airoha AN7581）
│   ├── cache-clean.yml           缓存清理（手动模式 + 每周轮换）
│   └── cache-keepalive.yml       缓存保活（每 3 天，防 7 天回收）
│
└── devices/                          每个机型一个目录；同机型多源码/多版本时在机型下再分变体子目录
    │                                    变体目录内统一结构：config/ + patches/ + scripts/ (+ 可选 files/) + README.md + 附加插件选择.txt
    ├── x60/                            锐捷 X60 / X60 Pro（同一机型，两种源码）
    │   ├── padavanonly/               padavanonly 源码：config/{base.config,devices.txt,extra-packages.config} + scripts/{diy-part1,diy-part2,gen-config,verify-config}.sh
    │   └── yuzhii0718/                yuzhii0718 源码：同上结构，base.config 独立一份
    ├── acrh17/                        ASUS ACRH17（同一机型，两个源码版本）
    │   ├── 24.10/                     ImmortalWrt 24.10：config/{base,extra-packages}.config + scripts/{diy-part1,diy-part2,gen-config,verify-config}.sh
    │   └── 23.05/                     ImmortalWrt 23.05（401 补丁 + sing-box 1.12.25）
    │       ├── config/{immortalwrt-23.05,extra-packages}.config
    │       ├── patches/ipq40xx-5.15/  401 内核补丁（官方 23.05 直接编会挂）
    │       ├── patches/feeds/packages/ sing-box 1.12.25 + Go 1.23.12 覆盖文件
    │       └── scripts/{diy-part1,diy-part2,gen-config,verify-config}.sh
    ├── f7005mv3/                     ZTE F7005MV3
    │   ├── config/{zte,reference,extra-packages}.config
    │   └── scripts/{gen-config,verify-config}.sh
    ├── d840n/                        Skyworth SK-D840N（ZX279133）
    │   ├── config/{zte,extra-packages}.config
    │   └── scripts/{diy-part1,diy-part2,gen-config,verify-config}.sh
    ├── pt1500-h01/                   友华 PT1500-H01（2.5G PON）
    │   ├── config/{rtl9617c,release}.config、config/required-packages.txt
    │   ├── scripts/{diy-part1,diy-part2}.sh、scripts/build-env/
    │   └── files/www/iptv.m3u8       rootfs 注入（IPTV 列表）
    └── xg-040g-md/                   Nokia XG-040G-MD（Airoha AN7581）
        ├── config/{an7581,nokia_xg-040g-md-ubi,extra-packages}.config
        ├── scripts/{diy-part1,diy-part2,prepare-*,patch-*,...}
        └── files/                    rootfs 注入文件
```

每个变体目录（如 `devices/acrh17/23.05/README.md`、`devices/x60/padavanonly/README.md`）都有自己的 README，描述该配置对应的源码、分区、插件和验证方式。

---

## 怎么触发

| Workflow | 输入 |
|---|---|
| `build-x60.yml` | `source`（padavanonly / yuzhii0718）、`branch`、`device`（X60 / X60-Pro）、`extra_plugins`、`scope`、`cache`、`upload_release` |
| `build-acrh17-2410.yml` | `scope`（firmware / toolchain-only）、`extra_plugins`、`upload_release` |
| `build-acrh17-2305.yml` | `scope`（firmware / toolchain-only）、`extra_plugins`、`upload_release` |
| `build-f7005mv3.yml` | `source`（venpeng / fxfall）、`scope`（firmware / toolchain-only）、`source_branch`（留空按 source：venpeng→next，fxfall→master）、`extra_plugins`、`cache`、`ccache`、`upload_release` |
| `build-d840n.yml` | `source`（venpeng / fxfall）、`scope`（firmware / toolchain-only）、`source_branch`（留空按 source：venpeng→next，fxfall→master）、`extra_plugins`、`cache`、`ccache`、`upload_release` |
| `build-pt1500-h01.yml` | `scope`（firmware / toolchain-only）、`branch`（默认 master）、`upload_release`、`reuse_toolchain`（源码固定 `crysister/rtl9617c-immortalwrt`，机型固定 `youhua_pt1500_h01_2p5g`，配置固定 `config/rtl9617c.config`） |
| `build-040g-md.yml` | `branch`（默认 master）、`extra_plugins`、`scope`、`prebuilt_host`、`ignore_cache`、`upload_release`、加密加速开关（机型固定 `nokia_xg-040g-md-ubi` / `an7581`，无需选 source/soc/profile） |
| `cache-clean.yml` | `mode`（list / rollover / prefix / all）、`prefix` |

路径：**Actions → 对应 workflow → Run workflow**。

> **`scope` 选项（全部机型都有，默认 `firmware`）**：`firmware` = 完整编译并出固件；`toolchain-only` = 只编译 tools + 工具链并保存缓存，不下载包、不编固件、不发 Release。固件编译容易超时（首次冷编 / 免费 runner 350 分钟上限）时，先跑一次 `toolchain-only` 把缓存建好，之后 `firmware` 直接命中工具链缓存。

---

## 缓存

所有机型共用 **`.github/scripts/openwrt-cache.sh`**（唯一缓存实现，参考 VIKINGYFY/OpenWRT-CI 的目录契约）：

| 项目 | 统一约定 |
|---|---|
| key 前缀 | `wrt-<机型>-<源码>-<分支>`（全部 `wrt-*` 命名空间） |
| 工具链 key | `<前缀>-tc-<上游完整提交号>`，`restore-keys` 前缀回退上一代；编完工具链先存 `-early` |
| dl key | `<前缀>-dl-<ISO 年周号>`（同周共享） |
| 缓存路径 | `.ccache` + `staging_dir/host*` + `staging_dir/tool*`；`build_dir` 不进缓存，host 包戳由 `freeze/thaw` 存进 `staging_dir/host/.builddir-stamps` |
| 恢复后处理 | `openwrt-cache.sh prepare`：还原戳镜像、写 `tmp/.build`、非 target stamp 与 `.prepared` 刷成当前时间、非破坏性自检 host/交叉工具链 |
| 自动轮换 | 构建成功后 `cache-rollover` job：每前缀只留本次工具链缓存 + 本周 dl |
| 保活 | `cache-keepalive.yml` 每 3 天按家族恢复最新一代，刷新 lastAccessedAt |

手动排障用 `cache-clean.yml`：`mode=list` 只看不删、`rollover` 每家族留最新一代、`prefix` 删指定前缀（如 `wrt-pt1500-h01`）、`all` 全清。

---

## 加一个新机型

1. 建目录 `devices/<机型名>/`；若同一机型有多份源码或多个版本，在其下再建变体子目录（如 `devices/acrh17/24.10/`、`devices/x60/padavanonly/`），放入 `config/`、`scripts/`（可从最接近的变体复制）
2. 复制最接近的 `build-*.yml`，把里面所有路径改成 `devices/<机型名>/<变体>/...`，改 `name:`、`concurrency.group`、缓存前缀
3. 目录统一为 `config/`（配置）、`patches/`（补丁，按需）、`scripts/`（脚本）、`files/`（rootfs 注入，按需）、`README.md`、`附加插件选择.txt`；脚本通过 `$CI_DIR/../config/` 找配置（见 `scripts/gen-config.sh`），保持这个相对关系即可
4. 在根 README 的机型表里加一行

**不要**跨机型共享 `config/` 或 `scripts/`——隔离是这套结构的核心，宁可复制也不要耦合。

---

## 约定

- 基础配置里只放平台必需包；可开关的插件放 `extra-packages.config`，由 `extra_plugins` 输入控制（`pt1500-h01` 按新上游方式直接维护 `config/rtl9617c.config`）；F7005MV3 / SK-D840N 把 `luci-app-prism`（支持 NPU 直通）放进 `extra-packages.config`：清单包含它时，workflow 自动把 mihomo + sing-box 内核（`prism-cores`）随固件内置，免去路由器启动后在线下载；`homeproxy` / `sing-box` 已停用（与 ZWRT 不兼容，开启会断网）
- 机型符号（`CONFIG_TARGET_*_DEVICE_*`）由 workflow 在 defconfig 前统一锁定追加
- 产物文件名保持上游默认（不加时间戳），Release 固定 tag 滚动覆盖
- 每次构建把实际生效的 `.config`、`build-info.txt`（源码全 SHA + feeds commit）放进产物，便于复现
