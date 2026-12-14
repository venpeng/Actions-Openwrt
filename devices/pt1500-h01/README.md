# PT1500-H01-CI

友华 **PT1500-H01**（Realtek **RTL9617C**，2.5G PON）的 OpenWrt FIT 固件云编译仓库。

> **从原厂刷到 OpenWrt 的完整流程见 [FLASHING.md](FLASHING.md)**（备份 → 刷 U-Boot →
> 生成 Factory → 刷固件），含机型指纹校验与救砖方法。

采用 P3TERX `Actions-OpenWrt` 的"定制层"思路：**本仓库不存 OpenWrt 源码**，只放
包集合、rootfs 默认值和防回归断言；GitHub Actions 在 runner 上克隆上游源码、编译、校验、发布。

- **上游基座**：`crysister/rtl9617c-immortalwrt` 的 `master` 最新提交（不固定 commit；
  要编上游其它分支，在 Run workflow 里填分支名）。ImmortalWrt + Linux 6.18。
- **上游参考仓库**：[lu-1991/rtl9617c-openwrt-CI](https://github.com/lu-1991/rtl9617c-openwrt-CI)
  —— 本目录的 workflow 结构、板级定制与 FIT 启动校验思路参考该仓库。
- **产物形态**：FIT ABI + squashfs + UBI，`root=/dev/fit0`（固件自洽，不依赖 bootloader 注入）
- **单机型**：机型固定 `youhua_pt1500_h01_2p5g`，没有机型下拉。

---

## 1. 硬件规格

| 项目 | 规格 |
|---|---|
| SoC | Realtek RTL9617C，4×ARM Cortex-A55，target `rtl9617c/generic`（包架构 `aarch64_cortex-a53`） |
| 有线 | `lan1` 2.5G（`phy_2p5g`）+ `lan2/3/4` GE |
| 上行 | PON（`rtl9617c-pon-control`），2.5G |
| 无线 | **无** —— DTS 里没有 `pcie` / `wifi` 节点 |
| USB | **无** —— DTS 里没有 `usb` 节点，也没有 `mmc` / `sdhci` |
| 存储 | SPI NAND + UBI；rootfs 以 FIT 子镜像挂在 `/dev/fit0` |
| 管理口 | `lan1`..`lan4` 桥接成 `br-lan`，`pon0` 为 WAN（上游 `02_network` 已定义） |

> H01 的网口命名、LED、sysupgrade 白名单**全部由上游提供**，本仓库不注入任何板级补丁。
> 这正是单机型版能删掉 `board/` 与 `scripts/apply-board.sh` 的原因。

---

## 2. 快速开始

1. Fork 本仓库（或直接用本仓库的 Actions）。
2. 打开 **Actions → Build PT1500-H01 (rtl9617c FIT) → Run workflow**：

   | 输入 | 默认 | 说明 |
   |---|---|---|
   | `source_branch` | `master` | 上游分支。默认取 `crysister/rtl9617c-immortalwrt` 的 master 最新提交；要编其它分支就填分支名 |
   | `upload_release` | `true` | 发布到固定 tag `pt1500-h01-2p5g` 的滚动 Release |
   | `prune_release` | `true` | 发布后删除该 Release 里不属于本次产物的旧附件 |
   | `build_initramfs` | `false` | 额外构建 initramfs 恢复镜像（+约 8 分钟，救砖用） |
   | `extra_plugins` | `true` | 编译 `configs/extra-packages.config` 里的额外插件（30 项）；选 `false` 只编平台必需包，排查用 |

3. 编译约 **1 小时**（命中 dl 缓存会明显更快）。产物在两处：
   - **Release**：`pt1500-h01-2p5g`（滚动覆盖），里面的 `.itb` 是裸文件，点开直接下，不用解压
   - **Artifacts**：`pt1500-h01-fit-youhua_pt1500_h01_2p5g`（唯一一份，GitHub 下载会打成 zip）。
     解压后含固件 + `config-*.config`（本次实际生效的 .config）+ `build-info.txt` + `sha256sums`

   `config-*.config` 是 defconfig 之后、真正参与编译的配置；想复现某次构建，
   拿它和 `build-info.txt` 里的 `SOURCE=` 那个 commit 一起就够了。

---

## 3. 刷机

**用 `immortalwrt-rtl9617c-generic-youhua_pt1500_h01_2p5g-squashfs-sysupgrade.itb`，不要用
`initramfs-recovery`**（后者跑在
内存里，重启即失、配置不保存，只适合救砖/试启动）。

```sh
# 路由器上（或 LuCI → 系统 → 备份/刷写固件）
sysupgrade -n /tmp/immortalwrt-rtl9617c-generic-youhua_pt1500_h01_2p5g-squashfs-sysupgrade.itb
```

产物用上游默认文件名，不带时间戳；编译时间写在 Release 说明与 `build-info.txt` 里。

---

## 4. 刷完的出厂默认值

| 项目 | 默认值 |
|---|---|
| 管理地址 | `192.168.1.1`（root 无密码，首登请自行设置） |
| 主机名 | `ImmortalWrt`（上游默认，未做任何替换） |
| 时区 | `Asia/Shanghai`，NTP 用国内源（aliyun / tencent / ntsc / cn.pool） |
| WAN | 上游默认（`pon0`，PPPoE 账号在 LuCI 里填） |
| 无线 | 无（硬件没有） |
| `anon_mount` | 关闭 —— FIT ABI 下只允许 `fit` / `rootfs_data`，防止把残留原厂 UBIFS 卷重放日志 |

默认值都是"仅在仍是出厂默认时才改"，用户动过的项不会被覆盖（`FORCE=0`，
见 `files/etc/uci-defaults/99-pt1500-h01-fit`）。

### LuCI 状态页温度

「状态 → 系统」页有两处温度，来源不同、互不重复：

| 显示项 | 提供者 | 数据来源 |
|---|---|---|
| `Temperature`（CPU） | `luci-app-rtl9617c-status-temp`（toys feed 挂件） | `luci.rtl9617c-system`，仅在 autocore 没显示温度时插入 |
| `PON 温度` | `files/.../10_system.js` 覆盖层 | `luci.rtl9617c-pon` 的 `transceiver.temperature_raw`（DDMI，s16 / 256 °C） |

型号那一行会追加 `(端口类别 , CPU 频率 , CPU 占用)`，频率取自 `cpu.current_khz`，
占用按 load1 / 4 核折算。任一数据不可用时显示 `—`，不影响页面其他字段。

覆盖层是**整文件替换** LuCI 默认的系统页 JS（源自 `xcc360/PT1570-R10-Actions`，
上游仓库同款），luci feed 后续若改动该页结构，固件仍按这份布局显示。

---

## 5. 编译流水线（31 步）

关键设计：

- **无板级注入**：上游 `image/Makefile`、DTS、`platform.sh`、`board.d` 都有 H01，
  `diy-part1.sh` 只做 feeds 去环（qt5base / fwknop 两个会让 `make defconfig` 失败的递归依赖）。
- **上游跟随 master**：Clone 只有一句 `git clone -b "$REPO_BRANCH" --single-branch --depth=1`，
  不指定 commit。每次实际用到的 commit 写进 `SOURCE_HASH` 与产物 `build-info`。
- **两次 defconfig + 硬断言**：机型在 `configs/pt-1500-h01.config` 里选中
  （`CONFIG_TARGET_rtl9617c_generic_DEVICE_youhua_pt1500_h01_2p5g=y`），`diy-part2.sh`
  只读取+校验、不复写（target 是单 profile choice，一次只编一个机型），
  再对包集合、ccache、initramfs、FIT 内核符号逐项断言，任何一条失败立即终止。
- **失败可读**：`make -j` 失败自动回退 `make -j1 V=s`，仍失败则把最后 120 行与
  `error:` / `No space left` / `Killed` 等关键行抓成 GitHub 注解，并上传 `build.log`。

### 5.1 initramfs 恢复镜像默认不编

`CONFIG_TARGET_ROOTFS_INITRAMFS` 会让内核**再编一遍**（内嵌 rootfs 的变体），实测多花约 8 分钟。
默认关闭，只出 `sysupgrade.itb`；需要救砖镜像时勾选 `build_initramfs`。

### 5.2 ccache 为什么要连 `CONFIG_DEVEL` 一起打开（踩过的坑）

上游 `config/Config-devel.in` 里 ccache 的定义是：

```
menuconfig DEVEL
config CCACHE
    bool "Use ccache" if DEVEL        # 有 "if DEVEL"
```

即 `DEVEL=n` 时该符号**不可见**，Kconfig 会把它强制回默认值 `n`，`.config` 里写的
`CONFIG_CCACHE=y` 会被 `make defconfig` 改写成 `# CONFIG_CCACHE is not set`。
只写 CCACHE 时 job 25 秒就失败退出。所以 `diy-part2.sh` 同时打开 `DEVEL=y`，
并显式关掉 `AUTOREBUILD`（`DEVEL=y` 会把它默认成 `y`，CI 里只会让 make 反复重编）。

### 5.3 Release 只保留最新一次编译

Release 是滚动语义（tag 固定），产物名固定，重编后同名附件直接覆盖。上传前先把"本次产物
清单"记下来，上传成功后再按清单**反删**其余附件（清理历史遗留的旧命名文件）；三道护栏：
清单为空跳过、待删数等于总数则中止、单个删除失败只 warning。顺序刻意是「先传后删」——
上传失败时旧产物仍在，不会出现空 Release。

---

## 6. 目录结构

```
.
├── diy-part1.sh                    # feeds 之后、加载 .config 之前：feeds 去环（唯一的"注入"）
├── diy-part2.sh                    # 加载 .config 之后：默认值 + 两次 defconfig + 硬断言
├── configs/
│   ├── pt-1500-h01.config           # 基础配置：平台必需包 + 机型选择
│   ├── extra-packages.config        # 额外插件清单，受 extra_plugins 开关控制
│   └── pt-1500-h01.reference.config # menuconfig 原始导出（存档对照，不参与构建）
├── files/
│   ├── etc/uci-defaults/99-pt1500-h01-fit   # 首启兜底：时区 / NTP / anon_mount
│   └── www/luci-static/resources/view/status/include/10_system.js
│                                            # 状态页覆盖层：PON 温度 + 频率 + 占用
├── scripts/
│   ├── preflight.sh                # 编译前静态自检
│   └── verify-fit-boot.py          # 产物 FIT 结构与 fit0 bootargs 校验
└── .github/workflows/build-pt1500-h01.yml（仓库根）
```

---

## 7. 刷完怎么验

1. **启动**：串口应出现 `mapped 1 uImage.FIT filesystem sub-image as /dev/fit0`，
   随后挂到 `/dev/fit0`（不是 `rootfs`）。
2. **网口**：`ip -br link` 应看到 `lan1..lan4`、`pon0`；`lan1` 是 2.5G。
3. **登录**：`192.168.1.1`，主机名 `ImmortalWrt`（型号显示 `Youhua PT1500-H01 2.5G`，来自 DTS）。
4. **拨号**：LuCI → 网络 → 接口，PPPoE 填账号密码，确认 `pppoe-wan` 起来。
5. **升级**：LuCI 里直接刷下一个 `sysupgrade.itb`，应能正常重启到新固件。

---

## 8. 常见问题

**Q：为什么没有"无线"菜单？**
H01 没有无线硬件（DTS 里没有 `pcie` / `wifi` 节点），固件里也不带 `wpad` / 驱动。

**Q：为什么没有 samba / FTP？**
这块板子没有 USB，也没有 `mmc` / `sdhci`，除 rootfs/overlay 外没有可共享的存储。
`upnp`（端口映射）和 `wol`（网络唤醒）与存储无关，保留。

**Q：能加插件吗？**
先看这个插件要不要受 `extra_plugins` 开关控制：

- **要（大多数情况）** → 加进 `configs/extra-packages.config`，一行一个符号，依赖包也一起写。
  `diy-part2.sh` 在 defconfig 前按开关写入，第 7 节会逐项校验；开关打开时丢包会直接报错，
  开关关闭时残留 `=y` 也会报错。
- **不要（平台必需，任何情况都要进固件）** → 加进 `configs/pt-1500-h01.config`，
  并在 `diy-part2.sh` 第 7 节的必需符号断言列表里补上同名符号。

可开关的插件不要写进基础配置 —— `scripts/preflight.sh` 会报「清单与基础配置重叠」。
改动后先本地跑 `bash scripts/preflight.sh`，它会检查清单项数、重叠、开关变量、
workflow 接线，不用等 CI。

**Q：插件的中文界面怎么来的？**
基础配置里 `CONFIG_LUCI_LANG_zh_Hans=y`，`luci.mk` 的
`luci-i18n-<app>-<lang>` 包 `DEFAULT:=LUCI_LANG_<lang>`，所以只要宿主插件被选中，
对应中文包会自动打开，不用在清单里逐个写。`diy-part2.sh` 第 7 节会打印
「中文语言包：N 个」，额外插件开启时 N 应 ≥ 8；少于这个数说明总开关没生效。

**Q：上游 master 前进导致编译失败怎么办？**
先看 `diy-part1.sh` 的去环逻辑是否还匹配 feeds 结构，再看 `diy-part2.sh` 的断言是否
指向已改名的符号。需要复现某次成功构建时，在 `source_branch` 里填当时 `build-info`
记录的 commit SHA（`git clone -b` 也接受 tag/SHA）。

---

## 9. 上游与致谢

| 项目 | 值 |
|---|---|
| 仓库 | [`crysister/rtl9617c-immortalwrt`](https://github.com/crysister/rtl9617c-immortalwrt) |
| 分支 | `master`（默认取最新提交，不固定 commit） |
| 基座 | ImmortalWrt + Linux 6.18；feeds 含 `crysister/rtl9617c-packages` |
| Actions 模板 | [`P3TERX/Actions-OpenWrt`](https://github.com/P3TERX/Actions-OpenWrt) |

> H01 的 DTS / LED / 网口 / 升级流程都来自上游，升级上游后建议按 §7 逐项复核。
