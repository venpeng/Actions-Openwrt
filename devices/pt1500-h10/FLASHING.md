# PT1500 刷机教程（原厂 → OpenWrt）

适用于友华 PT1500 系列（RTL9617C 平台）。整个流程分四步：**备份原厂 → 刷 U-Boot → 生成 Factory → 刷固件**。

用到的三个外部工具：

| 工具 | 作用 |
|---|---|
| [rtl9617c-migration-tools](https://github.com/lyq1996/rtl9617c-migration-tools) | 在原厂系统里跑，提供 Web 备份页 + 刷 `mtd0`（U-Boot） |
| [rtl9617c-uboot](https://github.com/lyq1996/rtl9617c-uboot) | 带 Web 恢复页的 U-Boot 镜像 |
| [rtl9617c-factory](https://github.com/lyq1996/rtl9617c-factory) | 从原厂 `env` 分区提取 MAC / SN，生成 64 KiB Factory 镜像 |

---

## 0. 先确认能不能刷

**判断标准是 BL2/BL31 指纹，不是型号名。**

同一 RTL9617C 平台的所有机型共享 BL2（DDR 初始化）和 BL31（ATF），只有 BL33（U-Boot 本体）按机型不同。migration-tools 的校验逻辑就是：

```rust
// src/board.rs
pub fn known_boot(digests: &PayloadDigests) -> bool {
    all().iter().any(|board| board.bl2 == digests.bl2 && board.bl31 == digests.bl31)
}
```

只比 BL2 + BL31。所以只要这两项与已登记机型一致，就能刷对应的 U-Boot。

### 已登记的 PT1500-H10 指纹

```
型号       PT1500-H10-CT-2P5G
compatible youhua,pt1500-h10-ct-2p5g
bl2        ef55fb47e7b0b2a4c6118880395feebf5c72835257369fdc3dcf2eef1f2fdbcb
bl31       94d2b5fb6e81a0026bf6428ea55b953c0b28861d8673df02f28f8dbd1ae9642c
bl33       61e6270d1901421b401f76bc0ebd2209c3fe6058e8d03e1b5fa3f8c9a2db7a41
```

### 验证方法（在原厂系统里，零风险）

```sh
cd /tmp
chmod +x rtl9617c-migration-tools
./rtl9617c-migration-tools
# 浏览器打开 http://<设备IP>:3333/
```

看页面显示的识别结果：

| 显示 | 含义 | 能否刷 |
|---|---|---|
| `PT1500-H10-CT-2P5G` | BL2/BL31/BL33 全同 | 能，就是同一块板 |
| `boot matches: PT1500-H10…` | BL2/BL31 相同，仅 U-Boot 不同 | **能**，同平台 |
| `unknown (BL2 xx…, BL31 yy…)` 前缀对不上 | BL2 都不同 | 不要刷 |

第二、三种情况页面会给出本机 BL2/BL31 的 hash 前缀，与上面的 `ef55…` / `94d2…` 对照即可。

**同一平台的不同型号（如带电话口的 H10 与不带电话口的 H01）通常落在第二种。** 电话口在固件里本来就没有语音驱动，DTS 里只有一个 `LED_FXS` 灯定义，刷完那颗口是不可用的死口，其余功能一致。

BL2 不同意味着 DDR 初始化参数不同，强行刷入会起不来，只能靠串口 XModem 抢救。

---

## 1. 准备文件

| 文件 | 来源 | 大小 |
|---|---|---|
| `rtl9617c-migration-tools` | release v0.2.0 的单个二进制 | 1.0 MB |
| `youhua-pt1500-h10-ct-2p5g.boot.bin` | release v0.5.0 | 2.0 MB |
| `pt1500-factory.bin` | 自己生成（第 4 步） | 64 KiB |
| OpenWrt 固件 `.itb` | 本仓库 Release | ~45 MB |

**U-Boot 必须取 `.boot.bin`（完整 boot 分区镜像），不要用 `.fip.bin`。** migration-tools 按 `BOOT_SIZE`（2 MiB）解析输入，只认完整镜像。

---

## 2. 备份原厂分区（不可跳过）

### 2.1 开 telnet

友华/运营商定制固件的入口因版本而异，常见几个，逐个试：

```
http://192.168.1.1/webcmcc/gui_device_info.html?password=!@qw34er&username=root
http://192.168.1.1/webcmcc/telnet.html?password=!@qw34er&username=root
http://192.168.1.1/cgi-bin/telnet.asp
```

第一个页面能看到 `telnet=0/1` 状态；如果是 0，用第二个勾选启用。然后在 Windows「启用或关闭 Windows 功能」里装 Telnet 客户端，`telnet 192.168.1.1`。

### 2.2 把工具传进去

设备上一般有 busybox 的 `wget`，电脑起个 HTTP 服务最快：

```sh
# 电脑上（工具所在目录）
python -m http.server 8000
```

```sh
# 设备 telnet 里
cd /tmp
wget http://<电脑IP>:8000/rtl9617c-migration-tools
chmod +x rtl9617c-migration-tools
./rtl9617c-migration-tools
```

没有 `wget` 就试 `tftp -g -r rtl9617c-migration-tools <电脑IP>`。

### 2.3 下载全部分区

浏览器打开 `http://<设备IP>:3333/`，在「备份目标」里逐个下载。**至少保留**：

| 分区 | 用途 |
|---|---|
| `mtd0`（boot） | 原厂 U-Boot，救砖唯一依靠 |
| `mtd1`（env） | **Factory 的 MAC / SN 来源**，丢了无法重新生成 |
| `mtd2`（env2） | env 备份副本，与 mtd1 互为备用 |
| `mtd4`（ubi_device） | 原厂业务数据，可回退 |

> `mtd1` 里的 `kp_ucaBaseMacAddr`、`kp_szXponSN`、`kp_szSerialNumber` 是设备身份，固件里不包含，丢了运营商侧注册不上。

---

## 3. 刷 U-Boot

在 `http://<设备IP>:3333/` 页面上传 `youhua-pt1500-h10-ct-2p5g.boot.bin`。

工具会读取本机 `mtd0` 的 BL2/BL31，与上传镜像的对应 payload 逐字节比对，不一致会拒绝（除非手动强制）。

成功标志：

```
Both FIP slots rewritten in /dev/mtd0 (12 eraseblocks, standby first, readback verified);
U-Boot 232752 bytes, 0 bytes headroom
```

fip0 和 fip1 两个槽位都会写，并且先写备用槽再写主槽，所以中途断电也还有一份可启动的副本。

**工具只写 `boot`（mtd0）**，`env`、`env2`、`ubi_device` 保持原样。

---

## 4. 生成 Factory

必须在刷完 U-Boot 之后、进 OpenWrt 之前完成，输入是第 2 步导出的 `mtd1` 和 `mtd2`。

factory 仓库没有 release，需要自己编译（纯 Rust，无平台依赖）：

```sh
git clone https://github.com/lyq1996/rtl9617c-factory
cd rtl9617c-factory
cargo build --release --locked

./target/release/rtl9617c-factory build \
  --model youhua-pt1500-h10-ct-2p5g \
  --env mtd1_env.bin \
  --env2 mtd2_env2.bin \
  -o pt1500-factory.bin
```

输出会打印各字段的偏移、大小与 CRC32。**结果必须是 65536 字节**（`CONFIG_RTK_FACTORY_SIZE=0x10000`）：

```sh
ls -l pt1500-factory.bin    # 65536
```

核对提取结果：

```sh
./target/release/rtl9617c-factory dump \
  --model youhua-pt1500-h10-ct-2p5g \
  --env mtd1_env.bin --env2 mtd2_env2.bin
```

MAC / SN 与机身标签不一致就不要往下走。

---

## 5. 进 U-Boot Web 恢复页

1. 断电
2. **按住 Reset 不放**，插电
3. 等指示灯变成流水灯
4. 网线接 **1GE 口**（U-Boot 里没有 2.5G PHY 驱动，插 2.5G 口不通）
5. 电脑设为自动获取 IP（U-Boot 自带 DHCP 服务）
6. 访问 `http://192.168.0.1/`

如果没进恢复页而是正常启动了，断电重来一次——U-Boot 可能从 fip1 启动而不是 fip0。

---

## 6. 写 Factory + 刷固件

U-Boot 的板级布局（`board/youhua/pt1500-h10-ct/layout.c`）在 UBI 上定义了两个卷：

```c
{ "factory", RTK_VOL_DATA,     CONFIG_RTK_FACTORY_SIZE, false },
{ "fit",     RTK_VOL_FIRMWARE, 0,                       true  },
```

对应页面上的两个操作：

**6.1 导入 Factory** —— 在「Factory」页选 `pt1500-factory.bin`（65536 字节）。

**6.2 刷固件** —— 上传 `immortalwrt-rtl9617c-generic-youhua_pt1500_h10_2p5g-squashfs-sysupgrade.itb`，写入 `fit` 卷。

两项都成功后再重启。

---

## 7. 验证

| 检查 | 预期 |
|---|---|
| 串口日志 | `mapped 1 uImage.FIT filesystem sub-image as /dev/fit0` |
| 网口 | `ip -br link` 有 `lan1..lan4`、`pon0` |
| 登录 | `192.168.1.1`，主机名 `ImmortalWrt` |
| 型号显示 | `Youhua PT1500-H10 2.5G`（来自 DTS） |
| MAC | `ip link show lan1` 与机身标签一致 |

MAC 一致说明 Factory 写对了。

---

## 8. 救砖与回退

### 走 BL2 XModem（唯一兜底）

只要 BL2 没坏，就还能救。需要 TTL 串口（115200）：

1. 上电，启动过程中连续按 `?`
2. 按 `M` 进入菜单
3. 按 `F`
4. 通过 xmodem 上传 `youhua-pt1500-h10-ct-2p5g.fip.bin`
5. 等待自动重启
6. 进 Web 恢复页上传完整的 `.boot.bin`

### 常见故障对照

| 现象 | 原因 | 处理 |
|---|---|---|
| 按 Reset 上电不出现流水灯 | U-Boot 没写进去，或从 fip1 启动 | 断电重来一次 |
| Web 打不开 192.168.0.1 | 插了 2.5G 口 | 换 1GE 口 |
| Factory 导入报大小不符 | 文件不完整或被改过 | 重新生成，确认 65536 字节 |
| 刷完起不来 | `fit` 卷没写成功 | 回 U-Boot 重刷 |
| 完全无输出 | BL2 损坏 | 串口 XModem（上面的流程） |

### 回原厂

用第 2 步的 `mtd0` 备份，通过 XModem 写回，再把原厂的 `ubi_device` 写回。所以 **mtd0 和 mtd4 的备份别删**。

---

## 开刷前最后确认

1. `:3333` 页面显示的 BL2/BL31 与 H10 指纹一致（否则别刷）
2. `mtd1` / `mtd2` 已经导出到电脑
3. 网线插的是 1GE 口
4. 有 TTL 串口线作为最后兜底
