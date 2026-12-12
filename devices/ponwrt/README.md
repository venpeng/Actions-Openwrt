# PonWrt CI — Airoha AN758x PON 云编译

> **本目录 = PonWrt 的定制层**（2026-12-12 从 [Actions-Ponwrt](https://github.com/venpeng/Actions-Ponwrt)
> 的 master 迁移而来），对应 workflow 是仓库根的 `.github/workflows/build-ponwrt.yml`。
> 文中所有 `configs/`、`scripts/`、`files/`、`packages/` 路径都相对本目录（workflow 里已加
> `devices/ponwrt/` 前缀）；与 `build-acrh17` / `build-f7005mv3` / `build-pt1500-h01` /
> `build-x60` 互不影响。

基于 P3TERX `Actions-OpenWrt` 模板重构，源码指向 [pbs05/ponwrt](https://github.com/pbs05/ponwrt)（默认分支 `master`）。
产出 AN7581 / AN7583 PON 光猫的 OpenWrt 固件，带机型选择、磁盘释放和滚动构建缓存。

> **上游参考仓库**：[qwe-qaq/Actions-OpenWrt-AN758X](https://github.com/qwe-qaq/Actions-OpenWrt-AN758X)
> —— 本 workflow 的结构、缓存策略与 AN758x 板级适配参考该仓库；本机用的是
> `profile=nokia_xg-040g-md-ubi`（Nokia XG-040G-MD，XG-PON ONU）。

## 快速开始

免费 runner 单次上限 6 小时（job 350 分钟），首次全量编译（工具链 + 内核 + 全包）大概率超时，按这个顺序跑：

1. **Warm Build Cache** → `soc=an7581和an7583`、`prebuilt_host=预编译`，把工具链缓存建起来
2. **Build PonWrt** → 选 `soc` / `profile` → `scope=firmware` 出固件
3. 仍然超时：把 `configs/*.config` 里不需要的 luci-app / 语言包删掉再提交

> 不预热也能直接跑 `firmware`——缓存是滚动式的，第一次跑完会自动存下工具链。预热只是给怕超时的人用的。

## 输入项

### `build-ponwrt.yml`

| 输入 | 取值 | 说明 |
|---|---|---|
| `source` | `pbs05/ponwrt`（固定） | 源码仓库固定为上游 `pbs05/ponwrt`；原 `fork`（`qwe-qaq/ponwrt`）选项已于 2026-12-12 移除 |
| `branch` | 默认 `master` | 分支进缓存 key 前缀，预热与主流程必须一致。`wifi7-an4475` 只存在于 fork，本仓库已不提供该选项 |
| `soc` | `an7581` / `an7583` | |
| `profile` | 见下方机型表，`all` = 全机型 | 写错会在 `Validate configuration` 直接报错退出，不会静默全编 |
| `scope` | `firmware` / `toolchain-only` | 后者只建工具链缓存，不出固件、不发 Release |
| `prebuilt_host` | `true`（默认）/ `false` | `true` 用 runner 的 Go/Rust/LLVM，快 1.5~2.5 小时；`false` 全部从源码编，产物可复现 |
| `ignore_cache` | `false` / `true` | 跳过缓存恢复强制重编（仍会存新一代） |
| `upload_release` | `true` / `false` | `false` 只留 Artifact |
| `opt_arm64ce` / `opt_chacha` / `opt_eip93` | `0` / `1` | 加密加速，见文末 |
| `extra_plugins` | `false`（默认）/ `true` | 额外插件。清单在 `configs/extra-packages.config`：开=逐条写入，关=逐条写成 `not set` |

### 四个工作流

| 工作流 | 触发 | 作用 |
|---|---|---|
| `build-ponwrt.yml` | 手动 | 恢复缓存 → 编译 → 存缓存 → 轮换旧代 |
| `warm-cache.yml` | 手动 / 每周一 03:17 | 预热。`soc` 和 `prebuilt_host` 都是三选一，两个都选「和」的选项 = 4 个 job 并行 |
| `cache-keepalive.yml` | 每 3 天 | 逐条真实恢复，避开 `actions/cache` 的 7 天未访问回收 |
| `cache-clean.yml` | 手动 / 每周一 04:20 | `rollover` 每族留最新一代 / `backup` 只清 Release 备份 / `all` 全删 |

## 支持的机型

| SoC | profile |
|---|---|
| AN7581 | `fiberhome_hg5382a` `fiberhome_an4475-g2`† `fiberhome_hg5585f-ct` `fiberhome_hg5585f-cu` `gemtek_xg2010g` `nokia_xg-040g-md-ubi` `nokia_xg-040g-tf-ubi` `unionman_ung00a` `znxt_zn504xg-d` `znxt_zn515xg-d` `h3c_hm2004-du`※ |
| AN7583 | `nokia_xg-040g-mf` `nokia_xg-040g-mf-ubi` |

※ `h3c_hm2004-du` 额外依赖私有仓库 `openwrt-fttr`（FTTR 驱动 / 控制端 / FPGA 固件）与 `luci-app-fttr`，缺凭证时 `diy-part1.sh` 会直接报错退出。

† `fiberhome_an4475-g2` 的板级 DTS / profile 只在 **`qwe-qaq/ponwrt`**（`pbs05/ponwrt` 尚未合入）。本 workflow 已固定 `pbs05/ponwrt`，选这个机型会在 `Validate configuration` 阶段因机型符号不存在而失败——需要它请到原 `Actions-Ponwrt` 仓库编。`factory` UBI 卷为 **2 MiB**（AN4-2MiB 容器）。FTTR 后端三件套（`h3c-fmcs` / `openwrt-fttr` / FPGA 固件）是 HM2004-DU 专属，本机用 SoC 内置下行 PON，**不启用** `ADD_FTTR`。

  另有 **`wifi7-an4475` 分支的 vendor full-MAC 驱动路线**，与 `master` 的 mt76 路线互斥，见下一节。

## AN4475-G2 vendor Wi-Fi 7 云编译（`wifi7-an4475` 分支）

原厂无线栈是 MediaTek **vendor full-MAC** 驱动（`mt_wifi` / `mtk_hwifi` / `mt7993` / `mt799b` / `wifi-profile`），不是 mt76/mac80211。`qwe-qaq/ponwrt@wifi7-an4475` 分支已把这套包放进 `package/custom/`，并**删除了 DTS 里的 `mediatek,mt76` PCIe 子节点**，让 vendor 驱动按 PCI `14c3:7993` / `14c3:799b` 绑定。两条路线互斥：

| | `master` + `configs/fiberhome_an4475-g2.config` | `wifi7-an4475` + `configs/fiberhome_an4475-g2-wifi7.config` |
|---|---|---|
| 驱动 | mt76 / mac80211（`kmod-mt7996e` + `kmod-mt7990-firmware`） | vendor full-MAC（`kmod-mt_wifi7` / `mt_hwifi` / `mt7993` / `mt799b`） |
| DTS | 有 `mt7990@0,0 { compatible = "mediatek,mt76" }` | 已删除该子节点 |
| 固件 | `mt7990_wm.bin` / `rom_patch` | `WIFI_RAM_CODE_MT7993_1_1.bin` / `WIFI_MT7993_PATCH_MCU_1_1_hdr.bin` / `MT7993_EEPROM.bin` |
| NPU 固件 | `en7581_npu_*.bin`（`airoha-en7581-npu-firmware`） | `en7581_MT7996_npu_*.bin`（`airoha-en7581-mt7996-npu-firmware`，与 DTS `firmware-name` 一致） |
| 校准 | mt76 默认 | `wifi_e2p.init` 从 Factory 分区提取 `e2p`（`0x14a800`） |

### 运行步骤

1. **Warm Build Cache**（可选但推荐）→ `soc=an7581`、**`branch=wifi7-an4475`**、`prebuilt_host=预编译`。缓存 key 含分支，预热与主流程必须填**同一个**分支。
2. **Build PonWrt** → **`branch=wifi7-an4475`**、`soc=an7581`、`profile=fiberhome_an4475-g2`、`scope=firmware`、`prebuilt_host=true`。

> ⚠️ 上面这套（`wifi7-an4475` 分支 + `fiberhome_an4475-g2`）只在 fork `qwe-qaq/ponwrt` 里成立。
> 本仓库 2026-12-12 起固定 `pbs05/ponwrt`、移除了 `source=fork` 选项，这一节已不适用，
> 需要该路线请回原 `Actions-Ponwrt` 仓库构建。
3. `Resolve device profile` 检测到 `REPO_BRANCH=wifi7-an4475` 会自动把 `CONFIG_FILE` 切到 `configs/fiberhome_an4475-g2-wifi7.config`，并导出 `WIFI7_VENDOR=true`；`Validate configuration` 会额外校验 vendor 包、MTK SDK Kconfig 符号、L1 profile 是否都在 defconfig 后存活，以及 mt76 冲突包是否已关闭。
4. 产物在 Artifact `OpenWrt_firmware_ponwrt-an7581-fiberhome_an4475-g2-prebuilt*` 与 Release tag `ponwrt-an7581-fiberhome_an4475-g2-prebuilt-wifi7-an4475`。

> 用 `pbs05/ponwrt` 或 `master` 跑 AN4475-G2 时保持原样即可（mt76 路线），本改动不会影响其它机型。

### 配置要点（`configs/fiberhome_an4475-g2-wifi7.config`）

- `CONFIG_PACKAGE_kmod-mt_wifi7` / `mt_wifi_osal` / `mt_hwifi` / `mtk_pci` / `connac_if` / `mt7993` / `mt799b` / `wifi-profile` / `mtwifi-cfg-ucode` / `mwctl` 全部 `=y`，与源码树 `image/an7581.mk` 的 `DEVICE_PACKAGES` 逐项对账（`Validate configuration` 会核对 `tmp/.targetinfo` 的 `Target-Profile-Packages`）。
- `CONFIG_MTK_HWIFI_MT7993=y` / `MT799B=y`：这两个符号在 `config.in` 里**没有 default y**，不写就选不中芯片包，且 `mt_hwifi/Makefile` 的 MT7993 固件安装块也不会执行。`RRO_MODE=5` / `OPTION_TYPE=1` / `INTR_OPTION_SET=4` 对齐原厂 EN7581 加载参数。
- `CONFIG_MTK_WIFI7_CHIP_MT7993=y`：触发 `mt_wifi7/Makefile` 安装 `MT7993_EEPROM.bin` 与 iPAiLNA / ePAeLNA 默认 bin。
- `CONFIG_DRIVER_11AC/AX/BE_SUPPORT=y`：`mt_wifi7` 的 `DEPENDS` 带 `+@DRIVER_11*` 三个符号，默认全是 n。
- `CONFIG_first_card_*`（`name="MT7993"`、`EEPROM_size="0x14a800"`、`EEPROM_name="e2p"`、`main_ifname="ra0;rai0"`），并显式 `# CONFIG_second_card is not set` / `# CONFIG_third_card is not set`（`l1profile.config.in` 里两者默认 y，是 MT7615）。`make-l1profile.py` 只认 `.config` 里显式出现的行，缺了会生成只有 `Default` 的空 `l1profile.dat`。
- `EEPROM_name` 必须用 `e2p`：`wifi_e2p.init` 在 `/lib/firmware/$FIRMWARE` 已存在时直接 return，若写 `MT7993_EEPROM.bin` 会命中包内自带的 7680 B 默认 blob，**跳过从 Factory 分区提取设备专属校准数据**。
- **不要**启用 `MTK_WIFI7_FAST_NAT_SUPPORT` / `WHNAT_SUPPORT` / `CONNINFRA_APSOC` / `MTK_HWIFI_WED_SUPPORT` / `EN_HWIFI_NPU_SUPPORT`：它们会引入本树不存在的 `kmod-mediatek_hnat` / `kmod-conninfra` / `kmod-warp`。参考仓库的 `mt7987-mt7993-be3600.config` 不能照搬。

### 编译后仍需实机验证

CI 只能证明「编译通过、镜像里固件齐全」，不能证明「加载成功、稳定联网」。刷机后请核对：`lspci -nn` 有 `14c3:7993`/`14c3:799b`、`lsmod` 中 vendor 模块按 AUTOLOAD 61→66 全部加载、`dmesg` 无 `request_firmware` 失败与 `Unknown symbol`、`/lib/firmware/e2p` 约 `0x14a800`、`iw dev` 生成 `ra0`/`rai0`、`wifi status` 正常，以及吞吐 / 长时间稳定性。

## 插件开关（`diy-part1.sh`）

默认只开 `ADD_AIROHA_NPU` / `ADD_LUCI_APP` / `ADD_FTTR`（本机用得上），其余开关都是 `false`。
开关须与 `configs/an7581.config` / `an7583.config` 里的 `=y` 一一对应：

| 开关 | 包 | 备注 |
|---|---|---|
| `ADD_AIROHA_NPU` | `luci-app-airoha-npu` | NPU 卸载 / CPU 频率 / Frame Engine / PPE 流表 |
| `ADD_XXEASYMESH` | `xxeasymesh` + `luci-app-xxeasymesh` | 预编译 aarch64 二进制，rootfs +7.4 MiB；不走 clone，包在本仓库 `packages/` |
| `ADD_LUCI_APP` | `luci-app-natmode`、`luci-app-pon-status`、`luci-app-igmpproxy` | NAT 类型三选一、PON 光模块卡片、IGMP Proxy 组播代理 Web 界面 |
| `ADD_FLUENT` | `luci-theme-fluent` | 与 `argon` / `bootstrap` 可共存 |
| `ADD_PASSWALL` | `luci-app-passwall` + `xray-core` / `sing-box` | 新版 passwall 把内核做成按需安装，config 里另开了两个 feeds 现成的 |
| `ADD_OPENCLASH` | `luci-app-openclash` | ⚠ 拖 Ruby 进构建，首次 +20~40 分钟 |
| `ADD_MOSDNS` | `luci-app-mosdns` | 本体用 feeds 的 `mosdns` |
| `ADD_SMARTDNS` | `luci-app-smartdns` | 本体用 feeds 的 `smartdns` |
| `ADD_TAILSCALE` | `luci-app-tailscale` | 本体用 feeds 的 `tailscale` |
| `ADD_LUCKY` | `luci-app-lucky` | 含 `lucky` 本体 |
| `ADD_OPENLIST` | `luci-app-openlist2` | 含 `openlist2` 本体 |
| `ADD_EASYTIER` | `luci-app-easytier` + `easytier` | 本体是 Rust 包，编译较慢 |
| `ADD_POWEROFF` / `ADD_OWQ_WOL` / `ADD_WATCHDOG` / `ADD_TASKPLAN` | 同名 `luci-app-*` | |
| `ADD_OAF` | `luci-app-oaf` + `appfilter` / `kmod-oaf` | 含内核模块 |

**要关掉某个插件，改两处**：脚本里 `ADD_xxx=false`，**并且**把两个通用 config 里对应的
`CONFIG_PACKAGE_xxx=y` 删掉（或改成 `# ...is not set`）。只改一处会不一致：
只关脚本 → `make defconfig` 把 `=y` 静默剔除；只关 config → 白 clone 一个仓库。

**四个「只用 feeds」的包**（`MOSDNS` / `SMARTDNS` / `PASSWALL` / `TAILSCALE`）：它们的本体
（`mosdns` / `smartdns` / `xray-core` / `sing-box` / `tailscale`）feeds 里已有同名包，
第三方源再拉一份会让索引里出现两个同名 `Package`，`package-metadata` 按扫描顺序挑一个、
行为不可预期。所以脚本只拷 luci 前端，本体一律用 feeds 的。

**XxEasyMesh（`ADD_XXEASYMESH`）不走 clone。** 上游只发 `xxeasymesh-<ver>-aarch64.tar.gz`，
没有源码仓，所以解包后的内容直接提交在本仓库：

| 位置 | 内容 |
|---|---|
| `packages/xxeasymesh/src/xxeasymeshd` | Go 静态二进制，7.4 MiB，sha256 = `PKG_HASH` |
| `packages/xxeasymesh/src/xxeasymesh.{init,config}` | procd 启动脚本 / 默认 UCI（`enabled=1`，Web 监听 `0.0.0.0:7890`） |
| `packages/xxeasymesh/src/xxeasymesh-join-ap.sh` | LuCI 里「转 AP 代理」调的 helper |
| `packages/xxeasymesh/src/vendors/*.json` | EasyMesh 厂商参数（MTK turnkey / H3C HL202） |
| `packages/luci-app-xxeasymesh/` | LuCI 视图 + `rpcd/xxeasymesh` + 菜单 / ACL |

`diy-part1.sh` 只做 `cp -a` 到 `package/custom/`；`Makefile` 的 `Build/Prepare` 会核对
`xxeasymeshd` 的 sha256、并在非 aarch64 架构上直接失败（预编译产物编不出别的架构）。
升级流程：解新 tar.gz 覆盖 `src/` → 改 `PKG_VERSION` 与 `PKG_HASH` → 重新跑一次构建，
不用改 workflow。装完之后：服务 → XxEasyMesh 看状态/日志，或直接 `http://<lan-ip>:7890/`。

`ADD_FTTR` 及其子开关只在 `h3c_hm2004-du` 下生效，其余机型自动跳过。

## 构建缓存（移植自 VIKINGYFY/OpenWRT-CI）

一份缓存 = 三个目录：

```
staging_dir/host*      host 工具 + hostpkg（go / python 在这）
staging_dir/tool*      交叉编译器
.ccache                编译对象缓存
```

**tools / toolchain 会不会重编，取决于 `staging_dir` 里的 compile 戳，不取决于缓存里
有没有 `build_dir`。** `make world` 的 `prepare` 依赖
`staging_dir/host/stamp/.tools_compile_<flags>` 和 `staging_dir/toolchain-*/stamp/.toolchain_compile`，
这两个戳存在且比源码树新，`tools/compile` 与 `toolchain/compile` 就整段跳过。

**但 host 包（golang / rust / python3）是另一回事。** 它们有四个戳，被拆在两处：
`staging_dir/hostpkg/stamp/.<pkg>_installed` 跟着缓存走，而
`build_dir/host/<pkg>/.built`、`.configured`、`.prepared_<md5>` 不在缓存路径里。
依赖链是 `installed ← built ← configured ← prepared`，缺了 built 这一层，make 就认为没编过，
整条链重做。**这就是 source 模式比 prebuilt 慢 20~40 分钟、多写 13~14 GB 的原因**——
golang 和 rust 每轮都在从源码自举。

所以 source 模式在编译结束时会把这三个戳单独冻一份到
`staging_dir/host/.builddir-stamps/`（只冻戳，不冻内容：100 来个包 × 3 个空文件，
压缩后不到 10 KB），下一轮 `prepare` 原样还原，mtime 保持不变。
**prebuilt 模式不冻**——那里的 go/rust 是指向 runner 的符号链接，换镜像后可能悬空，
宁可让同一条链重跑一遍自愈（`rust-prebuilt.mk` 已把 Prepare/Configure/Compile 置空，只花几秒）。

**精确命中 = 这份缓存就是当前这个提交编出来的**，两条通道都算：`actions/cache` 的
`cache-hit=true`，或 Release 资产名去掉 `.tzst` 后与本次 key 完全相同。只有精确命中时
`prepare` 才保留这两个戳；前缀回退、或 Release 取到的是旧代，都说明源码已变，脚本会删掉
它们迫使 make 重编（约 26 分钟，ccache 会加速）。当前提交通常在第一次构建时付这 26 分钟，
之后同提交重跑都是 0 分钟。

> 冻进去的 `build_dir` 戳不会误跳编译：`.prepared` 的文件名里带着包源码目录的内容 MD5
> （`PKG_FILES_MD5`），上游一改源码戳名就对不上，make 自然重建。target 侧的戳则完全不在
> 缓存里，所以固件包每轮照常重编。

| 通道 | 介质 | 特点 |
|---|---|---|
| ① 快通道 | `actions/cache` | 秒级，但 **7 天无访问即回收** |
| ② 备份通道 | Release `cache-backup` 资产 | 慢（~1 GB），**永不过期** |

恢复 ①→②，保存时两条都写（② 失败只 warning）。key 规则：

| | key |
|---|---|
| 写入 | `ponwrt-<源站>-<分支>-<SoC>-<prebuilt\|source>-<上游提交号>` |
| 恢复 | 同上前缀 + `-`（**前缀回退**） |

前缀不含配置、机型、diy 脚本——改这些不会让缓存失效；上游一提交就换一代，靠 `restore-keys` 回退到最近一代。旧代由 `cache-rollover` job 删掉，保证每个前缀只留一份。

**恢复后必须做三件事**（`scripts/pwrt-cache.sh prepare`），少一件就等于白命中：touch 非 target 的 stamp、写 `tmp/.build`、touch 目录本身。

**dl 缓存**（源码包，2~5 GB）单独一条，key 按周滚动 `ponwrt-dl-<源站 slug>-<分支>-<YYYYWW>`（`pbs05/ponwrt` → `pbs05-ponwrt`，与工具链 key 同一套规则）。保存在 `make download` 之后、编译之前——350 分钟一到 job 直接 cancel，放最后用 `always()` 也来不及跑。

**两种 host 模式不共用缓存**：`HOST_MODE` 进前缀。prebuilt 在 `staging_dir` 里留的是指向 runner 的符号链接，source 留的是真二进制，混用会让 make 误判「已安装」并在编译期报一个完全对不上的错。**warm-cache 必须和主流程选同一个模式**，否则预热白跑。

**rust 包的离线限制**：`openwrt-fttr` 的 Makefile 用 `cargo install --locked --frozen`，`--frozen` 禁止联网、只认 `dl/cargo` 里已有的 crate。`scripts/patch-cargo-offline.sh` 把 `--frozen` / `--offline` 摘掉，`--locked` 保留（版本仍锁死）。

## 客制化

| 位置 | 做了什么 |
|---|---|
| `files/sbin/cpuusage` + `scripts/patch-luci-cpuusage.sh` | 概览页 CPU 行改为 `USR: 2% SYS: 1% · CPU0 3% CPU1 0%…`（两次 `/proc/stat` 采差值，USR=`user+nice`、SYS=`system+irq+softirq`）。补丁只换 `popen()` 里一个命令字符串，前端和 ACL 都不动；任一环节失败只 warning，构建不受影响 |
| `files/sbin/tempinfo` | 概览页温度行：CPU / WiFi / PON 三个温度。顶部 `SHOW_PON_OPTICS=1` 可附带收发光/电流/电压（默认 0，因为 `luci-app-pon-status` 卡片已经完整展示，重复） |
| `diy-part2.sh` | 默认时区 `Asia/Shanghai`、5G 国家码 `CN` / 信道 `auto` / 频宽 `HE160`（不支持时回落到 `HE80`）；固件版本信息保持源码默认，不追加作者与构建时间 |
| `configs/extra-packages.config` | 额外插件清单：一行一个 `CONFIG_符号=值`，由 workflow 装配 `.config` 时逐条写入。加减插件只改这个文件，workflow 不用动。开关 `extra_plugins=false` 时不是「跳过」，而是逐条写成 `# ... is not set` |
| `files/etc/uci-defaults/` | 首启强制刷时区与无线参数的兜底脚本 |

### 额外插件（`configs/extra-packages.config`）

清单就是 kconfig / `diffconfig` 语法，一行一条，从 `make menuconfig` 里拷一行进来即可：

```kconfig
# LuCI ---> Applications ---> 动态域名 DNS（ddns-scripts 由依赖带出）
CONFIG_PACKAGE_luci-app-ddns=y

# 显式不装：用来盖掉机型 config 里的 =y
CONFIG_PACKAGE_luci-app-wol=n
```

`workflow` 在**装配 `.config` 那一步**（`Load custom configuration`，机型配置追加完之后）读它逐条写入，
再交给 `defconfig` 展开 —— 和「基础配置 + 机型 + 额外插件」一次成型的做法一致，不需要单独的 diy 脚本。
三点容易踩：

- **开关为 `false` 时不是「跳过」，而是逐条写成 `# ... is not set`。** 跳过的话，机型 config 里残留的
  同名 `=y` 会让「已关闭额外插件」看起来没生效；现在关就是真的关，构建末尾还会复核一遍有没有漏网的 `=y`。
- **机型 config 里已经固化 `=y` 的包不要放进来。** 因为「关」会显式置成 `not set`，放进来就等于
  关一次额外插件就把它从固件里删掉。`autocore`（概览页数据）和 `luci-theme-argon`（默认主题）
  16 个机型全部 `=y`，所以属于基础功能、不在清单里，也不受开关影响。
- **只放包 / 功能符号，不放 `CONFIG_TARGET_*`。** 机型符号会被 `defconfig` 按机型重新推导后覆盖，
  写在清单里既不生效也难排查。

工作流的「额外插件复核」直接读这个文件，不再维护第二份包名列表；`defconfig` 静默剔除（源码 feeds 里
没有该包）时只 warning 不阻断，看 `额外插件未进入 .config` 那行即可。

## NPU 固件

NPU 是 Airoha SoC 里的 RISC-V 核，host 侧驱动随内核编出，按固定名字找两个镜像：

| 镜像 | 文件名 | 上限 |
|---|---|---|
| rv32（text+rodata） | `airoha/en7581_npu_rv32.bin`（AN7583 为 `an7583_*`） | 2 MiB |
| data | `airoha/en7581_npu_data.bin` | 64 KiB |

由 ponwrt 自带的 linux-firmware 提供，在 `configs/<机型>.config` 写 `CONFIG_PACKAGE_airoha-en7581-npu-firmware=y` 即装进 rootfs。工作流不介入固件生成——要换就改这一行。

```sh
dmesg | grep -i npu           # probe 时打 fw version
ls -l /lib/firmware/airoha/   # 两个 bin 在位
```

缺文件或名字不符 → `-ENOENT` → 映射成 `-EPROBE_DEFER`，NPU 一直不绑定（`deferred probe pending` 里能看到具体文件名）；超限 → `-E2BIG`。

## 加密加速（可选）

| 开关 | 建议 | 适用 |
|---|---|---|
| `opt_arm64ce` | 改 `1` | IPSec / OpenVPN / TLS / dm-crypt，几乎总是开 |
| `opt_chacha` | 改 `1` | 跑 Xray / sing-box / WireGuard |
| `opt_eip93` | 保持 `0` | 只有大块 IPSec / 大文件 TLS 才有收益 |

**AN7581 和 AN7583 不一样**：AN7581 的 `/proc/cpuinfo` 里没有 `aes`，`/proc/crypto` 只有 `aes-generic`，单核 AES-128-GCM 约 32 MB/s，只能走 NEON 位切片（`AES_ARM64_BS`）；AN7583 有 `aes pmull sha1 sha2`，同样测试约 548 MB/s，可以走 Crypto Extensions。脚本读 `.config` 自动判断，不用手动切。

**EIP93 是个陷阱**：AN7581 确实内置（`crypto@1e004000`），但实测 AES 要 ≥512 字节才快过软件，MD5/SHA1/SHA2 在所有尺寸下都是软件更快，代理流量开着只会更慢。

验证：

```sh
grep -ao 'aes\|pmull\|sha1\|sha2' /proc/cpuinfo | sort -u   # AN7581 不会有 aes
cat /proc/crypto | grep -E '^name|^driver|^priority'
openssl speed -evp aes-128-gcm
openssl speed -evp chacha20-poly1305
```

> `CONFIG_CRYPTO_*` 是**内核编译符号**，必须写进 `target/linux/airoha/an7581/config-<kver>`。写进顶层 `.config` 会被 target config 覆盖——看起来配上了，实际不生效。

## 排错

| 症状 | 先看哪里 |
|---|---|
| `defconfig` 失败 | 日志里 `make defconfig` 那段的尾部 60 行 + 根因提示（`scripts/defconfig.sh` 输出） |
| 关键包「未启用，检查 feeds」 | 多数是上一步 defconfig 失败的连带；独立出现时查 `tmp/.packageinfo` 里有没有该包 |
| `Failed to download` / 编译期报缺 crate | `make download` 三次都失败会直接 error 退出，去那段输出搜 `ERROR:` |
| 缓存「命中」却仍然全量重编 | `prepare` 那步的三件事是否都做了；`Build host go/rust from source` 的 warning |
| 缓存永远 miss | `source` / `branch` / `soc` / `prebuilt_host` 四项是否和预热时一致 |
| `artifacts` 上传失败 | Artifact 存储配额（默认保留 90 天，几份固件就可能超） |
| 某个包「明明选了却没进固件」 | 产物里的 `config-<机型>.config` —— 就是 `defconfig` 之后真正驱动编译的那份 `.config`，直接看该符号在不在、是 `=y` 还是 `not set`，不用翻日志 |
| NPU 不绑定 | `dmesg \| grep -i npu`、`/lib/firmware/airoha/` 里的文件名和大小 |

## 已知限制

- 只有 `scope=firmware` 且编译成功才发 Release；`toolchain-only` 不发，空固件目录会跳过。
- Release tag 固定为 `<机型>-<分支>`，每次覆盖，所以每个机型只有一份固件，不是「保留最近 N 份」。
  固件文件名保持 OpenWrt 原名（如 `...-squashfs-sysupgrade.itb`，不带日期/时区），重编时同名资产被覆盖。
- NPU 只在三层路由模式生效，纯 AP 桥接时整机吞吐会掉到 2000 Mbps 左右。
- `repository_dispatch` 触发时所有 choice 输入都是空，走的是各 env 的回退值。
