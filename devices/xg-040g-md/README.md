# Nokia XG-040G-MD CI — Airoha AN7581 PON 云编译

> **本目录 = Nokia XG-040G-MD 的定制层**（2026-12-12 从 [Actions-Ponwrt](https://github.com/venpeng/Actions-Ponwrt)
> 的 master 迁移而来，上游源码为 `pbs05/ponwrt`），对应 workflow 是仓库根的 `.github/workflows/build-040g-md.yml`。
> 文中所有 `config/`、`scripts/`、`files/` 路径都相对本目录（workflow 里已加
> `devices/xg-040g-md/` 前缀）；与 `build-acrh17-2410` / `build-f7005mv3` / `build-pt1500-h01` /
> `build-x60` 互不影响。

基于 P3TERX `Actions-OpenWrt` 模板重构，源码指向 [pbs05/ponwrt](https://github.com/pbs05/ponwrt)（默认分支 `master`）。
**本仓库只编一台机器：Nokia XG-040G-MD（AN7581，XG-PON ONU，`nokia_xg-040g-md-ubi`）**，带磁盘释放和滚动构建缓存。其他 AN758x 机型的配置已移除。

> **上游参考仓库**：[qwe-qaq/Actions-OpenWrt-AN758X](https://github.com/qwe-qaq/Actions-OpenWrt-AN758X)
> —— 本 workflow 的结构、缓存策略与 AN758x 板级适配参考该仓库；本机用的是
> `profile=nokia_xg-040g-md-ubi`（Nokia XG-040G-MD，XG-PON ONU）。

## 快速开始

免费 runner 单次上限 6 小时（job 350 分钟），首次全量编译（工具链 + 内核 + 全包）大概率超时，按这个顺序跑：

1. **Warm Build Cache** → `soc=an7581`、`prebuilt_host=预编译`，把工具链缓存建起来
2. **Build PonWrt** → `scope=firmware` 出固件（机型固定 040g-md，无需选择）
3. 仍然超时：把 `config/*.config` 里不需要的 luci-app / 语言包删掉再提交

> 不预热也能直接跑 `firmware`——缓存是滚动式的，第一次跑完会自动存下工具链。预热只是给怕超时的人用的。

## 输入项

### `build-040g-md.yml`

| 输入 | 取值 | 说明 |
|---|---|---|
| `branch` | 默认 `master` | 分支进缓存 key 前缀，预热与主流程必须一致 |
| `scope` | `firmware` / `toolchain-only` | 后者只建工具链缓存，不出固件、不发 Release |
| `prebuilt_host` | `true`（默认）/ `false` | `true` 用 runner 的 Go/LLVM（+ 构建系统预编译 Rust 工具链 `tools/rust`），快 1.5~2.5 小时；`false` Go 等从源码编，产物可复现 |
| `ignore_cache` | `false` / `true` | 跳过缓存恢复强制重编（仍会存新一代） |
| `ccache` | `false`（默认）/ `true` | 打开 ccache 对象缓存（首次多编一个 ccache，之后 target 侧重编更快）；设 `CCACHE_COMPILERCHECK=content`、`CCACHE_SLOPPINESS=file_macro,locale,time_macros`、上限 2G，编译后输出 `ccache -s` 命中统计。启用时 `.config` 直接追加 `CONFIG_CCACHE=y`（本流程 defconfig 之后不再重跑，不涉及 `CONFIG_DEVEL` 依赖） |
| `upload_release` | `true`（默认）/ `false` | `false` 只留 Artifact |
| `opt_arm64ce` / `opt_chacha` / `opt_eip93` | 默认 `1` / `1` / `0` | 加密加速，见文末 |
| `extra_plugins` | `true`（默认）/ `false` | 额外插件。清单在 `config/extra-packages.config`：开=逐条写入，关=逐条写成 `not set` |

### 四个工作流

| 工作流 | 触发 | 作用 |
|---|---|---|
| `build-040g-md.yml` | 手动 | 恢复缓存 → 编译 → 存缓存 → 轮换旧代 |
| `warm-cache.yml` | 手动 / 每周一 03:17 | 预热。`soc` 和 `prebuilt_host` 都是三选一，两个都选「和」的选项 = 4 个 job 并行 |
| `cache-keepalive.yml` | 每 3 天 | 逐条真实恢复，避开 `actions/cache` 的 7 天未访问回收 |
| `cache-clean.yml` | 手动 / 每周一 04:20 | `rollover` 每族留最新一代 / `prefix` 清指定前缀 / `all` 全删 |

## 支持的机型

| SoC | profile | 说明 |
|---|---|---|
| AN7581 | `nokia_xg-040g-md-ubi` | Nokia XG-040G-MD，XG-PON ONU；源码固定 `pbs05/ponwrt@master` |

配置分两层：`config/an7581.config` 是 SoC 通用配置（`CONFIG_TARGET_airoha*`），
`config/nokia_xg-040g-md-ubi.config` 在其之上补机型符号与包。`Resolve device profile`
步骤固定选后者。

原仓库里的其他机型（FiberHome / Gemtek / H3C / Unionman / ZNXT / 040g-tf / 040g-mf）
的 config 已删除；`diy-part1.sh` 里针对 H3C / AN4475-G2 的 FTTR 分支保留但不触发，
以后换机型时可直接复用。

## 插件开关（`diy-part1.sh`）

默认只开 `ADD_AIROHA_NPU` / `ADD_LUCI_APP` / `ADD_ZMESH` / `ADD_ZMESH_AGENT`（本机用得上），其余开关都是 `false`。
`ADD_FTTR` 及 FTTR 子开关默认关闭 —— 040g-md 不支持 FTTR。
开关须与 config 里的 `=y` 一一对应（`ADD_ZMESH*` 对应的包清单在 `config/extra-packages.config`，受 `extra_plugins` 开关统一控制）：

| 开关 | 包 | 备注 |
|---|---|---|
| `ADD_AIROHA_NPU` | `luci-app-airoha-npu` | NPU 卸载 / CPU 频率 / Frame Engine / PPE 流表 |
| `ADD_LUCI_APP` | `luci-app-natmode`、`luci-app-pon-status`、`luci-app-igmpproxy` | NAT 类型三选一、PON 光模块卡片、IGMP Proxy 组播代理 Web 界面 |
| `ADD_ZMESH` | `zmesh`（`zmeshd-ir` / `zmeshd` / `zmesh-ctl`）、`luci-app-zmesh` | 跨厂商 Wi-Fi Mesh 控制端 + 802.11k/v/r 漫游；源 `xxxpush/xxmesh@main`，拷进 `package/custom` |
| `ADD_ZMESH_AGENT` | `zmesh-agent` | 受控节点微代理（EasyMesh R2 + ZMesh-Ext v1，标准 OpenWrt 后端）；源 `xxxpush/xxmesh-agent@main` |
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

`ADD_FTTR` 及其子开关只在 `h3c_hm2004-du` 下生效；本仓库只做 040g-md，所以这些开关实际都是空转。

## 构建缓存（全仓库统一 .github/scripts/openwrt-cache.sh）

缓存设计与 VIKINGYFY/OpenWRT-CI 保持同一目录契约，实现集中在仓库根
`.github/scripts/openwrt-cache.sh`，本机型原 `scripts/pwrt-cache.sh` 已删除。

一份缓存 = 三个目录：

```
staging_dir/host*      host 工具 + hostpkg（go / python 在这）
staging_dir/tool*      交叉编译器
.ccache                编译对象缓存
```

统一 key：`wrt-xg-040g-md-<prebuilt|source>-<源码>-<分支>`（`prebuilt`/`source` 分开，避免符号链接与真实二进制混用）：

| | key |
|---|---|
| 工具链 | `<前缀>-tc-<上游提交号>`（`-early` 为编完工具链的早期快照） |
| dl | `<前缀>-dl-<ISO 年周号>` |

- 恢复用 `restore-keys: <前缀>-tc-` 回退到最近一代；构建成功后 `cache-rollover` job 只留本次工具链缓存 + 本周 dl。
- 恢复后统一 `prepare`：还原 `build_dir` 的 host 包戳镜像、把非 target stamp 统一推到 `now+6h`、写 `tmp/.build`、自检 host/交叉 gcc。
- source 模式的 `build_dir` 戳（`.prepared*/.configured/.built`）由 `freeze` 冻进
  `staging_dir/host/.builddir-stamps/` 随缓存走（只冻空戳不冻内容）；prebuilt 模式不冻（go/rust 是指向 runner 的符号链接）。
- target 侧的 stamp 不在缓存里，固件包每轮照常重编。
- 7 天回收靠仓库级 `cache-keepalive.yml` 保活；统一不再使用 Release `cache-backup` 备份通道。

## 客制化

| 位置 | 做了什么 |
|---|---|
| `files/sbin/cpuusage` + `scripts/patch-luci-cpuusage.sh` | 概览页 CPU 行改为 `USR: 2% SYS: 1% · CPU0 3% CPU1 0%…`（两次 `/proc/stat` 采差值，USR=`user+nice`、SYS=`system+irq+softirq`）。补丁只换 `popen()` 里一个命令字符串，前端和 ACL 都不动；任一环节失败只 warning，构建不受影响 |
| `files/sbin/tempinfo` | 概览页温度行：CPU / PON 两个温度。顶部 `SHOW_PON_OPTICS=1` 可附带收发光/电流/电压（默认 0，因为 `luci-app-pon-status` 卡片已经完整展示，重复） |
| `diy-part2.sh` | 默认时区 `Asia/Shanghai`；固件版本信息保持源码默认，不追加作者与构建时间 |
| `config/extra-packages.config` | 额外插件清单：一行一个 `CONFIG_符号=值`，由 workflow 装配 `.config` 时逐条写入。加减插件只改这个文件，workflow 不用动。开关 `extra_plugins=false` 时不是「跳过」，而是逐条写成 `# ... is not set` |
| `files/etc/uci-defaults/` | 首启强制刷时区的兜底脚本 |

### 额外插件（`config/extra-packages.config`）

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

当前清单里的 Mesh 项（受 `extra_plugins` 开关统一开/关，包由 `diy-part1.sh` 的
`ADD_ZMESH` / `ADD_ZMESH_AGENT` 拉取）：

- `luci-app-zmesh` + `zmeshd` + `zmeshd-ir` + `zmesh-ctl`：Mesh 控制端（本机无 Wi-Fi，只作控制端纳管远端节点）
- `CONFIG_ZMESH_BUILD_FULL=y` / `CONFIG_ZMESH_ENABLE_DLOPEN=y`：协议模块全量内置 + 允许动态 `.so`
- `zmesh-agent` + `CONFIG_ZMESH_AGENT_MOD_ZWRT=y`：受控节点微代理（标准 OpenWrt 后端；与 `zmeshd` 同机时自动互斥停用）

## NPU 固件

NPU 是 Airoha SoC 里的 RISC-V 核，host 侧驱动随内核编出，按固定名字找两个镜像：

| 镜像 | 文件名 | 上限 |
|---|---|---|
| rv32（text+rodata） | `airoha/en7581_npu_rv32.bin`（AN7583 为 `an7583_*`） | 2 MiB |
| data | `airoha/en7581_npu_data.bin` | 64 KiB |

由 ponwrt 自带的 linux-firmware 提供，在 `config/<机型>.config` 写 `CONFIG_PACKAGE_airoha-en7581-npu-firmware=y` 即装进 rootfs。工作流不介入固件生成——要换就改这一行。

```sh
dmesg | grep -i npu           # probe 时打 fw version
ls -l /lib/firmware/airoha/   # 两个 bin 在位
```

缺文件或名字不符 → `-ENOENT` → 映射成 `-EPROBE_DEFER`，NPU 一直不绑定（`deferred probe pending` 里能看到具体文件名）；超限 → `-E2BIG`。

## 加密加速（可选）

| 开关 | 默认 / 建议 | 适用 |
|---|---|---|
| `opt_arm64ce` | 默认 `1` | IPSec / OpenVPN / TLS / dm-crypt，几乎总是开 |
| `opt_chacha` | 默认 `1` | 跑 Xray / sing-box / WireGuard |
| `opt_eip93` | 默认 `0`（保持关） | 只有大块 IPSec / 大文件 TLS 才有收益 |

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
| `No rule to make target '.../feeds/packages/lang/rust/rust-package.mk'` | 上游 2026-12 把 Rust 工具链收进构建系统、删了 packages feed 的 `lang/rust`。修复在两处：`Patch Rust package Makefiles (tools/rust)` 步骤（把 airoha-ponctl / airoha-pon-daemons 的 include 改到 `$(INCLUDE_DIR)/rust-package.mk`、删老 `PKG_BUILD_DEPENDS:=rust/host`、依赖变量换 `$(RUST_PKG_DEPENDS)`）＋机型 config 的 `CONFIG_RUST_TOOLCHAIN_PREBUILT=y`（编入 `tools/rust`）。缺任一处都会回到这个错 |
| 编译时报 `error: no matching package named 'aes' found` 或提示 `offline mode (via --offline)` | 新 `include/rust-package.mk` 默认给 cargo 加 `--offline`（要求包自带 vendor），并把 `CARGO_HOME` 从 `dl/cargo` 改成 `staging_dir/hostpkg/cargo`；没 vendor 的 Rust 包（`airoha-pon-daemons`）会以 Error 101 失败。`Relax cargo offline flags` 步骤（`scripts/patch-cargo-offline.sh`）负责摘掉 `include/` 等处的 `--frozen/--offline`（`--locked` 保留）并把 `dl/cargo` 预置到新 `CARGO_HOME`；`Validate configuration` 会提前拦截仍带 `--offline` 的情况 |
| 编译时 `cargo: command not found` / `Error 127`（airoha-ponctl） | 新 Rust 布局下 `$(CARGO)` 可能指向 `staging_dir/host/bin` 或 `staging_dir/target-*/host/bin`；缓存命中时 `tools/install` 被跳过，入口可能缺失。`Compile the firmware` 开头的 `ensure-rust-links.sh` 会用 runner 的 rustup 补齐两处 `cargo/rustc/rustdoc` 软链接并硬校验；失败会立刻 `::error::` 退出而不是等几十分钟，结论也会写进 `build-logs/rust-toolchain.txt` |
| 内核编译 `rust/core.o` 报 `already stable feature` / `intrinsic safety mismatch` | 新布局 + `CONFIG_RUST_TOOLCHAIN_PREBUILT=y` 时缓存里常有 `tools/rust` 装好的真实 `1.99.1` 工具链（与 `staging_dir/host/lib/rustlib/src/rust` 的 rust-src 同版本）。`prepare-rust.sh`/`ensure-rust-links.sh` 只补缺失或悬空入口，不覆盖已有可执行文件；若被覆盖成 runner 的 stable（如 `1.100.1`）就会出现 1.100.1 编译器编 1.99.1 core 源码的上述报错 |
| `artifacts` 上传失败 | Artifact 存储配额（默认保留 90 天，几份固件就可能超） |
| 某个包「明明选了却没进固件」 | 产物里的 `config-<机型>.config` —— 就是 `defconfig` 之后真正驱动编译的那份 `.config`，直接看该符号在不在、是 `=y` 还是 `not set`，不用翻日志 |
| NPU 不绑定 | `dmesg \| grep -i npu`、`/lib/firmware/airoha/` 里的文件名和大小 |

## 已知限制

- 只有 `scope=firmware` 且编译成功才发 Release；`toolchain-only` 不发，空固件目录会跳过。
- Release tag 固定为 `<机型>-<分支>`，每次覆盖，所以每个机型只有一份固件，不是「保留最近 N 份」。
  固件文件名保持 OpenWrt 原名（如 `...-squashfs-sysupgrade.itb`，不带日期/时区），重编时同名资产被覆盖。
- NPU 只在三层路由模式生效，纯 AP 桥接时整机吞吐会掉到 2000 Mbps 左右。
- `repository_dispatch` 触发时所有 choice 输入都是空，走的是各 env 的回退值。
