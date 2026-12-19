# Actions-OpenWrt ACRH17 —— 23.05

一条 GitHub Actions 流水线，编 ASUS ACRH17（OpenWrt 机型名 `asus_rt-ac42u`，`ipq40xx/generic`）。

源码：**官方**`immortalwrt/immortalwrt`，分支 `openwrt-23.05`，内核 5.15。

> 本目录从独立分支 `acrh17-23.05` 迁入 master；同机型 24.10 版本在 `devices/acrh17/24.10/` + `build-acrh17-2410.yml`，
> 两套配置、workflow 各自独立，互不影响。

## 为什么要带一个内核补丁

官方 23.05 的 ipq40xx **直接编会挂**，在 `target/linux` 阶段（跑了半小时以后）报：

```
applying .../401-mmc-sdhci-msm-comment-unused-sdhci_msm_set_clock.patch
Hunk #1 FAILED at 1814.
```

原因：分支把内核更到 5.15.198，但 `target/linux/ipq40xx/patches-5.15/401-*.patch` 还是旧上下文 ——
stable 给 `sdhci_msm_set_clock` 加了一行 `struct mmc_ios ios`，`msm_set_clock_rate_for_bus_mode`
也从 2 参数变成 3 参数，hunk 行号对不上。

处理办法：`devices/acrh17/23.05/patches/ipq40xx-5.15/` 下放了一份按 5.15.198 刷新的同名补丁，
`scripts/diy-part1.sh` 在 feeds 更新前把它覆盖进源码树。补丁随仓库走，构建时不联网取。

上游哪天自己修好了，脚本会发现源码树里没有这个文件（或内容已经一致），跳过替换并打日志，不会报错。

## feeds 覆盖：sing-box 1.12.25 + Go 1.23.12

官方 `immortalwrt/packages` 的 `openwrt-23.05` 分支已经冻结：

- `net/sing-box` 停在 **1.11.15**
- `lang/golang` 停在 **1.21.13**，而 sing-box 1.12.25 的 `go.mod` 要求 `go >= 1.23.1`

所以在 `patches/feeds/packages/` 下随仓库带了两份覆盖文件，`scripts/diy-part2.sh`
在 feeds 安装之后、`make defconfig` 之前覆盖到 `feeds/packages/`：

| 覆盖目标 | 来源 | 版本 |
| --- | --- | --- |
| `net/sing-box/Makefile` | `immortalwrt/packages@openwrt-24.10` | 1.12.25（`PKG_HASH` 与 codeload tarball 的 sha256 一致） |
| `lang/golang/*`（整目录） | `sbwml/packages_lang_golang@23.x` | Go 1.23.12，预编译 bootstrap，适配 23.05 构建系统 |

脚本复制后会断言 sing-box 版本必须是 `1.12.25`，不是就直接失败。

## 怎么用

`Actions` → `Build ImmortalWrt ACRH17 23.05` → `Run workflow`，三个输入：

| 输入 | 取值 | 说明 |
| --- | --- | --- |
| `scope` | `firmware`（默认） / `toolchain-only` | 后者只编译 tools + 工具链并保存缓存，不编固件；固件编译总超时时先跑它预热 |
| `extra_plugins` | `true`（默认） / `false` | 是否编译 `config/extra-packages.config` 里的插件 |
| `upload_release` | `true` / `false` | `false` 只上传 Artifact，不发 Release |

LAN 网关保持上游默认的 `192.168.1.1`，不再提供网段下拉。

## 配置怎么组织

`.config` 不是一份死文件，每次构建现拼：

```
devices/acrh17/23.05/config/immortalwrt-23.05.config   基础配置（不含机型符号、不含额外插件）
devices/acrh17/23.05/config/extra-packages.config      额外插件清单
devices/acrh17/23.05/scripts/gen-config.sh           基础配置 + 机型 + 插件 → openwrt/.config
devices/acrh17/23.05/scripts/verify-config.sh        defconfig 之后校验，30 秒内暴露静默丢包
```

`gen-config.sh` 干四件事：

1. 拷基础配置
2. 剔掉 `CONFIG_TARGET_*_DEVICE_*` / `CONFIG_TARGET_PROFILE` / `CONFIG_TARGET_MULTI_PROFILE` / `CONFIG_DEFAULT_*`
3. 追加机型符号 `CONFIG_TARGET_ipq40xx_generic_DEVICE_asus_rt-ac42u=y`
4. 按 `extra_plugins` 逐条写入插件：`true` 写 `=y`，`false` 写 `# CONFIG_x is not set`

机型符号必须追加而不是留在文件里 —— 否则换机型要改配置文件；而且 defconfig 会静默丢弃源码树里不存在的设备符号、回落到子目标默认机型，编出来是别的机器的固件。所以 `verify-config.sh` 在 defconfig 后硬性检查这一点。

## 改配置的两种姿势

**加 / 减插件**：只改 `config/extra-packages.config`，一行一条：

```
CONFIG_PACKAGE_luci-app-ttyd=y
CONFIG_PACKAGE_ttyd=y          # 依赖也写上，关闭开关时才会一起 not set
```

不用碰基础配置，也不用改 workflow。

**改其它选项**（内核、包、文件系统…）：本地 `make menuconfig` 导出完整 `.config`，直接覆盖 `config/immortalwrt-23.05.config` 即可。脚本带兜底清理，即使里面混进了机型符号、`CONFIG_DEFAULT_*`、插件符号，也会被正确剔除/覆盖 —— 不用手工删。

## 本地先验证再推送

不用等 CI 跑几十分钟，本地造个假源码树就能验脚本逻辑（在仓库根目录执行）：

```bash
D=devices/acrh17/23.05
mkdir -p /tmp/ow/target/linux/ipq40xx/image
echo 'define Device/asus_rt-ac42u' > /tmp/ow/target/linux/ipq40xx/image/generic.mk

bash $D/scripts/gen-config.sh /tmp/ow $D/config/immortalwrt-23.05.config true
grep -c '^CONFIG_PACKAGE_.*=y' /tmp/ow/.config      # 292
bash $D/scripts/verify-config.sh /tmp/ow true
```

## 产物

Artifact：`OpenWrt_firmware_<机型>_<日期时间>`，同时发 Release（tag `<年.月.日_时分>_<机型>`）。

包里除固件外还带两样：

- `config-immortalwrt-23.05-<日期>.config` —— **展开后的 .config**，即 `make defconfig` 之后真正驱动本次编译的那份
- `build-info.txt` —— 源码 / 分支 / 提交号 / 机型 / sing-box 版本 / 内核版本 / 额外插件开关

排查「某个插件为什么没进去」时先看这两样，别去翻日志。

## 目录

```
.github/workflows/build-acrh17-2305.yml  唯一流水线
devices/acrh17/23.05/
├── config/immortalwrt-23.05.config 基础配置
├── config/extra-packages.config    额外插件清单
├── patches/ipq40xx-5.15/           要覆盖进源码树的内核补丁（401-sdhci-msm）
├── patches/feeds/packages/         sing-box 1.12.25 + Go 1.23.12 覆盖文件
├── scripts/gen-config.sh           生成 .config
├── scripts/verify-config.sh        defconfig 后校验
├── scripts/diy-part1.sh            feeds 更新前：替换 401 内核补丁
├── scripts/diy-part2.sh            feeds 更新后：覆盖 sing-box/Go + WiFi SSID
└── 附加插件选择.txt                 插件菜单路径备忘（人工参考，CI 不读）
```

基础配置里 `CONFIG_TARGET_PREINIT_IP` 仍是 `192.168.1.1`，那是镜像预初始化阶段的临时地址，
选 `11.1` 也不影响正常使用，所以没动它。

## License

[MIT](LICENSE) © [P3TERX](https://p3terx.com)
