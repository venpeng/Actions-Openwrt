# Actions-OpenWrt 多机型编译仓库

一个仓库、一套目录约定，同时维护多台设备的 OpenWrt/ImmortalWrt 固件云编译。每个机型有独立的源码、配置、脚本和缓存命名空间，改动其中一台不会影响其他机型。

产物发布到各自 `Release`（滚动覆盖），同时保留 `Artifacts`（30 天）。

---

## 支持机型

| 机型 | 源码 | 产物 | Workflow |
|---|---|---|---|
| **锐捷 X60 / X60 Pro**（padavanonly） | `padavanonly/mt7986` | `sysupgrade.bin` | `build-x60.yml` |
| **锐捷 X60 / X60 Pro**（yuzhii0718） | `yuzhii0718/mt7986` | `sysupgrade.bin` | `build-x60.yml` |
| **ASUS ACRH17** | ImmortalWrt `24.10` | `sysupgrade.bin` | `build-acrh17.yml` |
| **ZTE F7005MV3** | ZWRT（中兴 ZX279133） | `squashfs-sysupgrade.bin` | `build-f7005mv3.yml` |
| **友华 PT1500-H10 / H01**（H10 多一路电话口，其余相同） | rtl9617c-immortalwrt（Realtek RTL9617C） | `squashfs-sysupgrade.itb` | `build-pt1500-h10.yml`（H10）<br>`build-pt1500-h01.yml`（H01） |
| **Nokia XG-040G-MD**（XG-PON ONU） | PonWrt（Airoha AN7581） | `squashfs-sysupgrade.itb` | `build-ponwrt.yml` |

> 两种产物格式不要混：`rtl9617c` 平台（PT1500 / PT1570）是 FIT 镜像 `.itb`，
> 由 U-Boot 写 `fit` 卷；`zx279133` 平台（F7005MV3）是 UBI/squashfs 布局的 `.bin`，
> 完整文件名为 `immortalwrt-zte-zx279133-zte_f7005mv3-squashfs-sysupgrade.bin`。

**PT1500-H10 与 PT1500-H01 是同一块板**，硬件只差 H10 多一路电话口（FXS），其余完全相同，
所以包集合与配置基本一致；两个 `build-*.yml` 只是各自固定对应机型的 profile，按机器选 workflow 即可。

PonWrt 部分是迁入的定制层（原 `Actions-Ponwrt` 仓库），profile 默认 `nokia_xg-040g-md-ubi`，
详见 `devices/ponwrt/README.md`。除本机外的 AN7581/AN7583 机型（fiberhome / gemtek / unionman /
znxt / h3c）在该 workflow 的 `profile` 下拉里同样可选。

> **PonWrt 上游参考仓库**：[qwe-qaq/Actions-OpenWrt-AN758X](https://github.com/qwe-qaq/Actions-OpenWrt-AN758X)
> —— 本仓库 `devices/ponwrt/` 的 workflow 结构、缓存策略与板级适配思路参考该仓库；
> 源码默认指向上游 `pbs05/ponwrt`，需要 AN4475-G2 / `wifi7-an4475` 板级时把 `source` 切到 `qwe-qaq/ponwrt`。

> **PT1500-H01 上游参考仓库**：[lu-1991/rtl9617c-openwrt-CI](https://github.com/lu-1991/rtl9617c-openwrt-CI)
> —— `devices/pt1500-h01/` 的 workflow 结构、板级定制与 FIT 启动校验参考该仓库，
> 源码本体指向 `crysister/rtl9617c-immortalwrt`（分支可在 Run workflow 里切）。

`yuzhii0718` 与 `padavanonly` 是**同一批机型的两份源码**（配置和脚本各存一份，互不影响），由 `build-x60.yml` 的 `source` 下拉切换。

---

## 目录结构

```
.
├── .github/workflows/
│   ├── build-x60.yml          锐捷 X60 / X60 Pro（两套源码）
│   ├── build-acrh17.yml    ASUS ACRH17
│   ├── build-f7005mv3.yml        ZTE F7005MV3
│   ├── build-pt1500-h10.yml      友华 PT1500-H10
│   ├── build-pt1500-h01.yml      友华 PT1500-H01（2.5G PON）
│   ├── build-ponwrt.yml          Nokia XG-040G-MD 等 Airoha AN758x PON 机型
│   ├── cache-clean.yml           缓存清理（手动模式 + 每周轮换）
│   └── cache-keepalive.yml       缓存保活（每 3 天，防 7 天回收）
│
└── devices/
    ├── yuzhii0718/
    │   ├── config/base.config           基础配置（不含机型/插件符号）
    │   ├── config/extra-packages.config 额外插件清单
    │   ├── config/devices.txt           机型清单（本源码支持的设备）
    │   └── scripts/ci/*.sh              生成 / 校验 / 缓存脚本
    ├── padavanonly/                     同上，配置独立一份
    ├── acrh17/
    │   ├── config/base.config
    │   ├── config/extra-packages.config
    │   ├── diysh/acrh17/diy-part1.sh    feeds 更新前
    │   ├── diysh/acrh17/diy-part2.sh    feeds 更新后（按 LAN_IP 改网关/SSID）
    │   └── scripts/ci/*.sh
    ├── f7005mv3/
    │   ├── config/base/{zte,reference}.config
    │   ├── config/extra-packages.config
    │   └── scripts/ci/*.sh              gen-config / verify-config / cache
    ├── pt1500-h10/
    │   ├── configs/{pt-1500-h10,extra-packages}.config
    │   ├── diy-part1.sh, diy-part2.sh
    │   ├── files/                       注入 rootfs 的文件（uci-defaults 等）
    │   └── scripts/{preflight.sh,verify-fit-boot.py}
    ├── pt1500-h01/
    │   ├── configs/{pt-1500-h01,pt-1500-h01.reference,extra-packages}.config
    │   ├── diy-part1.sh, diy-part2.sh
    │   ├── files/                       注入 rootfs 的文件
    │   ├── FLASHING.md                  原厂 → U-Boot → OpenWrt 完整刷机流程
    │   └── scripts/{preflight.sh,verify-fit-boot.py}
    └── ponwrt/                          Airoha AN758x（从 Actions-Ponwrt 迁入）
        ├── configs/{<profile>,extra-packages}.config   17 个机型配置
        ├── diy-part1.sh, diy-part2.sh
        ├── files/                       注入 rootfs 的文件
        ├── packages/                    仓库自带包（xxeasymesh 等）
        └── scripts/                     缓存 / 板级 patch / 预编译准备
```

每个 `devices/<机型>/README.md` 描述该机型自己的源码、分区、插件和验证方式。

---

## 怎么触发

| Workflow | 输入 |
|---|---|
| `build-x60.yml` | `source`（padavanonly / yuzhii0718）、`branch`、`device`（X60 / X60-Pro）、`extra_plugins`、`scope`、`cache`、`upload_release` |
| `build-acrh17.yml` | `extra_plugins`、`upload_release` |
| `build-f7005mv3.yml` | `extra_plugins`、`cache`、`ccache`、`upload_release` |
| `build-pt1500-h10.yml` | `extra_plugins`、`upload_release`、`prune_release`、`build_initramfs` |
| `build-pt1500-h01.yml` | `source_branch`（默认 master）、`extra_plugins`、`upload_release`、`prune_release`、`build_initramfs` |
| `build-ponwrt.yml` | `source`（默认 `pbs05/ponwrt`，可选 `qwe-qaq/ponwrt`）、`branch`（默认 master）、`soc`（an7581 / an7583）、`profile`（默认 `nokia_xg-040g-md-ubi`）、`extra_plugins`（默认开启）、`prebuilt_host`、`cache`、`upload_release` 等 |
| `cache-clean.yml` | `mode`（list / rollover / prefix / all）、`prefix` |

路径：**Actions → 对应 workflow → Run workflow**。

---

## 缓存

`actions/cache` 每仓库上限 10 GB，条目 7 天不访问会被回收，所以做了三层控制：

| 机制 | 位置 | 说明 |
|---|---|---|
| 前缀隔离 | 每个机型独立前缀 | `<机型>-<源码>-<分支>-tc-<提交号>`，互不挤占 |
| 自动轮换 | `build-*.yml` 末尾的 `cache-rollover` job | 每次构建成功只留当前一代，旧代删除 |
| 保活 | `cache-keepalive.yml` | 每 3 天按精确 key 恢复一次，刷新 lastAccessedAt |

手动排障用 `cache-clean.yml`：`mode=list` 只看不删、`rollover` 每前缀留一代、`prefix` 删指定前缀、`all` 全清。

---

## 加一个新机型

1. 建目录 `devices/<机型名>/`，放入 `config/`、`scripts/ci/`（可从最接近的机型复制）
2. 复制最接近的 `build-*.yml`，把里面所有路径改成 `devices/<机型名>/...`，改 `name:`、`concurrency.group`、缓存前缀
3. 在该机型脚本里确认 `$CI_DIR/../../config/` 的相对关系仍然成立（脚本位于 `scripts/ci/`，配置位于 `config/`，天然成立）
4. 在根 README 的机型表里加一行

**不要**跨机型共享 `config/` 或 `scripts/`——隔离是这套结构的核心，宁可复制也不要耦合。

---

## 约定

- 基础配置里只放平台必需包；可开关的插件放 `extra-packages.config`，由 `extra_plugins` 输入控制
- 机型符号（`CONFIG_TARGET_*_DEVICE_*`）不进基础配置，由各机型的 `gen-config.sh` 在 defconfig 前追加
- 产物文件名保持上游默认（不加时间戳），Release 固定 tag 滚动覆盖
- 每次构建把实际生效的 `.config`、`build-info.txt`（源码全 SHA + feeds commit）放进产物，便于复现
