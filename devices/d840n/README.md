# Actions-OpenWrt ZWRT —— 创维 SK-D840N

一条 GitHub Actions 流水线，编 **Skyworth SK-D840N**（创维 SK-D840N 移动版 `vid=5`，无 Wi-Fi；`zte/zx279133`，内核 7.3）。

- 源码：默认 `https://github.com/venpeng/ZWRT`（个人 fork，`next` 分支）；`source` 下拉可切官方 `https://github.com/fxfall/ZWRT`（`master` 分支，官方 next 已改名 master）
- 机型：`skyworth_sk-d840n`（多制式 10G PON ONU，ZX279133 双核 / 512M RAM / 256M SPI-NAND；1× 2.5G RTL8226/8221B + 3× 1G + 双 USB）
- 引导：原厂 `zxboot` 纯 FIT `kernel1` 槽 + 196M 拼接动态 UBI（`zxboot-ubi`，TTL 免改 U-Boot 环境变量）
- 代理：**prism（`luci-app-prism`，支持 NPU 直通）**；homeproxy / sing-box 已停用（与 ZWRT 不兼容，开启会断网）
- 额外插件：见 `config/extra-packages.config`（与 F7005MV3 一致）

## 怎么用

`Actions` → `Build Skyworth SK-D840N` → `Run workflow`，七个输入：

| 输入 | 取值 | 说明 |
| --- | --- | --- |
| `source` | `venpeng`（默认） / `fxfall` | 源码仓库：`venpeng` = 个人 fork（默认分支 `next`）；`fxfall` = 官方（默认分支 `master`，已无 next） |
| `source_branch` | 留空（默认） / `next` / `master` / `nnp` 等 | 源码分支；留空按 `source` 自动：`venpeng`→`next`，`fxfall`→`master`；也可手填其它分支 |
| `scope` | `firmware`（默认） / `toolchain-only` | 后者只编译 tools + 工具链并保存缓存，不编固件；固件编译总超时时先跑它预热 |
| `extra_plugins` | `true`（默认） / `false` | 是否编译 `config/extra-packages.config` 里的插件（27 项，含 `luci-app-prism` 代理——清单保留它时自动内置 mihomo + sing-box 内核，以及 `luci-app-zmesh` Mesh 控制端、`luci-app-zte-oc` 调频插件、`luci-app-zte-audit` 行为审计） |
| `cache` | `enable`（默认） / `disable` | `disable` = 不读不写缓存，冷编译排障用 |
| `ccache` | `false`（默认） / `true` | 打开后首次多编一个 ccache，之后 target 侧重编更快；会自动开启 `CONFIG_DEVEL`（Kconfig 里 `CCACHE` 挂在 `DEVEL` 下），并设 `CCACHE_COMPILERCHECK=content` 防止工具链时间戳变化导致缓存失效 |
| `upload_release` | `true` / `false` | `false` 只上传 Artifact，不发 Release |

产物：Artifact `ZWRT_skyworth_sk-d840n_<日期>`（含 `config-zwrt-skyworth_sk-d840n-<日期>.config`
和 `build-info.txt`），同时发布到 Release（tag `zwrt-skyworth_sk-d840n-<日期>-<run>`）。
固件文件：

- `immortalwrt-zte-zx279133-skyworth_sk-d840n-squashfs-sysupgrade.bin`（正式持久化包）
- `immortalwrt-zte-zx279133-skyworth_sk-d840n-initramfs.itb`（内存引导包）

## 缓存设计

重复编译快不快，取决于「工具链能不能复用」。这里的做法是：

| 机制 | 说明 |
| --- | --- |
| key | 统一 `wrt-d840n-<源码>-<分支>-tc-<上游提交号>`（`.github/scripts/openwrt-cache.sh` 生成） |
| restore-keys | 同前缀 `-tc-`，提交号变了也能命中上一代（前缀回退） |
| 缓存内容 | `staging_dir/host*`（host + hostpkg，go 在这）、`staging_dir/tool*`（交叉编译器）、`.ccache` |
| dl 缓存 | 同为统一前缀：`wrt-d840n-<源码>-<分支>-dl-<年周号>`，只按周滚动 |
| build_dir 戳 | 只把 `.prepared/.configured/.built` 空文件戳冻进 `staging_dir/host/.builddir-stamps`，不冻内容（build_dir 有 13~14 GB） |
| 恢复后处理 | 共享脚本 `prepare`：还原戳镜像 → 非 target stamp 推到未来 +6h → 写 `tmp/.build` → host/交叉 gcc 自检 |
| 保活 | `cache-keepalive.yml` 每 3 天按家族恢复一次最新一代，刷新访问时间 |
| 旧代清理 | 构建成功后 `cache-rollover` 作业只留本次工具链缓存 + 本周 dl；每周一 `cache-clean` 再轮换一次 |

**为什么必须冻 build_dir 的戳**：`include/host-build.mk` 的依赖链是
`installed ← built ← configured ← prepared`，其中只有 `installed` 在
`staging_dir` 里，另外三个在 `build_dir`。build_dir 不缓存 → 恢复后 make 认为
「没编过」→ golang 从 go1.4 完整自举（多 20~40 分钟）。冻的只是几百个 0 字节空文件，
zstd 后不到 10 KB。

## 配置怎么组织

```
config/zte.config            基础配置（已剥离机型/profile/插件符号）
config/extra-packages.config 额外插件清单（27 项，按 附加插件选择.txt）
scripts/gen-config.sh        基础配置 + 机型 -> openwrt/.config
scripts/diy-part1.sh         feeds 更新前钩子（换源 / 追加 feed 等）
scripts/diy-part2.sh         额外插件（含 prism 代理与 Prism 内核）+ 其它默认值定制（defconfig 前写入 .config）
scripts/verify-config.sh     defconfig 后校验：目标/机型/内核/语言/插件/代理（prism）/Prism 内核/调频/审计/Mesh（zmesh）/主题
（缓存助手统一为仓库根 `.github/scripts/openwrt-cache.sh`，本目录不再维护 cache.sh）
.github/workflows/build-d840n.yml（仓库根）     主流程
.github/workflows/cache-keepalive.yml（仓库根）     缓存保活（每 3 天）
.github/workflows/cache-clean.yml（仓库根）         缓存清理（每周轮换 + 手动模式）
附加插件选择.txt             插件菜单路径备忘（人工参考，CI 不读）
```

流程和其它机型一致：

1. **`diy-part1.sh`**（源码 clone 后、feeds 更新前）：换 feeds 源 / 追加 feed / 改源码树默认值；
   当前为空钩子（ZWRT 的 feeds 已钉在提交上，保持上游原样）
2. **`gen-config.sh`**：拷基础配置并兜底清理，追加机型符号：
   `CONFIG_TARGET_zte_zx279133_DEVICE_skyworth_sk-d840n=y` + `CONFIG_TARGET_PROFILE="DEVICE_skyworth_sk-d840n"`，
   并校验机型真的存在于 `target/linux/zte/image/`（含 `boards/`，递归查 `*.mk`），不存在直接失败
3. **`diy-part2.sh`**（.config 生成后、`make defconfig` 前）：按 `extra_plugins` 开关把
   `config/extra-packages.config` 逐条写入 `.config`：`true` 写 `=y`，`false` 写
   `# CONFIG_x is not set`；`luci-app-prism=y` 由清单控制：清单包含它时自动写
   `CONFIG_PACKAGE_prism-cores=y`（mihomo + sing-box 内核随固件内置，无需在界面上在线安装），
   删掉清单里该行则不编 prism 也不装内核；`luci-app-homeproxy` / `sing-box` 始终置 n
   （homeproxy 与 ZWRT 不兼容，开启会断网）；`extra_plugins=false` 时整份清单（含 prism 与内核）一并关闭；
   其它默认值定制（LAN IP、主机名、SSID 等）也写在这里
4. **`verify-config.sh`**：`defconfig` 后校验目标 / 机型 / 内核 / 语言 / 额外插件 / 代理（prism）/ Prism 内核 / 调频与审计 / Mesh（zmesh 及其依赖）/ 主题

> **内核从哪来**：workflow 的 `Fetch Prism cores` 步骤（`extra_plugins=true` 且清单包含 `luci-app-prism` 时执行）调用
> `.github/scripts/fetch-prism-cores.sh`，从 prism 在线安装所用的同一批 NPU 版 Release
> （`v62p7w24s9-pixel/mihomo-zte`、`v62p7w24s9-pixel/sing-box-zte`）下载 `linux-arm64` `.gz`，
> 按 `SHA256SUMS` 校验并解压，在源码树生成最小包 `package/fxfall/prism-cores`，
> 安装到 `/etc/prism/core/mihomo` 与 `/etc/prism/core/sing-box`，路由器无需再联网下载。
> 清单不含 `luci-app-prism` 或 `extra_plugins=false` 时不会生成该包。

机型符号必须追加而不是留在文件里 —— 否则换机型要改配置；而且 defconfig 会静默丢弃
源码树里不存在的设备符号、回落到子目标默认机型，编出来是别的机器的固件。
`verify-config.sh` 在 defconfig 后硬性检查这一点。

> 额外插件写入放在 `diy-part2.sh`（defconfig 之前）：必须先删同名行再追加，避免同一符号
> 出现两次、后写的被 Kconfig 前一次值带偏；同时 `extra_plugins=false` 时会把清单里的
> 依赖也一起写成 `is not set`，不会留下孤儿依赖包。

## 换机型 / 换源码

- **换机型**：D840N 的板级定义在 `target/linux/zte/image/boards/community/skyworth_sk-d840n.mk`；
  换同平台其它机型时改 workflow 的 `DEVICE` / `DEVICE_NAME`，并确认源码树该目录下有对应 `define Device/<机型>`。
- **换分支**：Run workflow 里改 `source_branch`（留空按 `source` 自动：`venpeng`→`next`，`fxfall`→`master`）。
  缓存 key 带分支名，切分支会换一套缓存 —— 第一次是冷编译。
- **换源码**：Run workflow 里用 `source` 下拉切 `venpeng`（个人 fork）/ `fxfall`（官方）；要换别的仓库再改 workflow 的 `REPO_URL` / `REPO_BRANCH`。缓存前缀跟着 `<源站>-<分支>` 变，
  不会串味。
- **加插件**：只改 `config/extra-packages.config`，一行一条；依赖也写上，
  这样 `extra_plugins=false` 时不会留下孤儿依赖包。不需要改 `diy-part2.sh`，
  它只负责按清单和开关写入。

## 常见坑

| 现象 | 处理 |
| --- | --- |
| `feeds update` 报 `couldn't find remote ref` / `unable to read tree` | `feeds.conf.default` 里钉的提交在上游被 rebase 掉了；换一个可达的提交（本地 clone 后 `git cat-file -e <sha>^{commit}`） |
| 冷编译很慢（1~2 小时） | 正常：内核 7.3 + 全量 world。第二次起命中缓存，工具链那 40~70 分钟会省掉 |
| 恢复缓存后仍重编工具链 | 看日志里 `host 戳 installed=… built=…`；`built=0` 说明 `openwrt-cache.sh freeze` 没跑或缓存是旧的 |
| 缓存 7 天后消失 | `cache-keepalive.yml` 每 3 天保活；也可以手动触发一次构建重新生成缓存 |
| `Image too big` | 先 `extra_plugins=false` 跑通，再逐个加回来 |
| 刷机 | 见 ZWRT 上游 `docs/flashing/ttl-flash-sk-d840n.md`（TTL + TFTP 引导 `initramfs.itb`，再刷 `sysupgrade.bin`；6 个原厂只读/校准分区严禁覆盖） |
