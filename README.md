# macOS High Sierra 10.13.6 上 Renesas USB 3.0 扩展卡的读取延迟修复

这个补丁修改苹果的 `AppleUSBXHCI` 驱动，解决 Intel Mac 上的 Renesas USB 3.0 扩展卡能识别 U 盘，但挂载缓慢、单次读取要等数秒的问题。

仅适用于 **macOS 10.13.6（17G14042）** 和 **Renesas PCI ID `1912:0015`**。

> [!WARNING]
> **安装和使用本补丁需要关闭 SIP（System Integrity Protection）。**
> **Requires SIP disabled. Experimental, system-wide kernel driver patch.**
>
> 修改驱动会使苹果的原始签名失效。关闭 SIP 会降低整机保护，影响同一台 Mac 上的其他系统。补丁可能造成 USB 失效、无法启动或数据丢失。只建议在有独立备份、可现场恢复的测试机上使用。请先恢复原版驱动，再重新开启 SIP。仅离线生成补丁无需关闭 SIP。

仓库只提供脚本。生成器在本机读取原版驱动，核对 SHA-256 后生成修补版。仓库不包含苹果驱动文件。

## 适用范围

- macOS High Sierra **10.13.6，构建号 17G14042**，仅接受下方原版 SHA-256。
- 实测 PCI ID **1912:0015**，revision 02，单个 AppleUSBXHCIPCI 控制器。
- 安装脚本检查控制器。补丁本身**全局生效**，以后接入其他 xHCI 控制器也会受到影响。
- 不要用于其他构建、叠加其他补丁或跳过哈希检查。系统更新后须重新核对版本。

## 原理与实测

补丁在 `AppleUSBXHCIRequest::prepare` 中改动 7 个字节，将非等时传输的中断目标从 1 调整到 0。涉及五处直接设置和两处传给 addTD 的参数。保留 IMOD 设置和等时传输路径。

原版首批 512 字节读取每次约 6.14 秒，控制器计数约每 2.048 秒推进一次。安装补丁并重启后，SanDisk Extreme 以 SuperSpeed 连接，exFAT 卷正常挂载。两次绕过文件缓存的 128 MiB 顺序读取分别为 **213.26 和 213.88 MB/s**。另两次读取内容的 SHA-256 一致。结果支持中断路由假设，尚未直接跟踪硬件中断。

仅在一台机器验证。未验证主动写入、热插拔、睡眠唤醒、多设备和长期稳定性。公开版脚本已通过原版生成、逐字节比对、逆向还原、错误输入拒绝及设备检查。实机安装使用早期脚本，未重复执行公开版的管理员安装和回滚流程。

## 先检查和离线测试

在仓库目录运行。High Sierra 自带的 Python 2.7 可用。离线生成器也兼容 Python 3。

```bash
sw_vers -buildVersion
bash manage.sh check
KEXT=/System/Library/Extensions/IOUSBHostFamily.kext
REL=Contents/PlugIns/AppleUSBXHCI.kext/Contents/MacOS/AppleUSBXHCI
/usr/bin/python -ES test-roundtrip.py "$KEXT/$REL"
/usr/bin/python -ES patch_xhci.py "$KEXT/$REL" AppleUSBXHCI-patched.bin
```

生成器拒绝覆盖已有文件。安装脚本会从备份重新生成，无需复制 AppleUSBXHCI-patched.bin。可用 `/usr/bin/python -ES patch_xhci.py --reverse AppleUSBXHCI-patched.bin original.bin` 在本地验证逆向还原，这一步只生成文件。

| 文件 | SHA-256 |
| --- | --- |
| 原版 AppleUSBXHCI | `e55a67af70dabd133c501de1d67067c1eefa923cce8db6a9bf9d81bfb5801858` |
| 修补版 AppleUSBXHCI | `6b1b96e5f01b48372f56398c5d3f5ba163b6532393ff92784a013ab4e3584d9c` |

## 备份与安装

1. 先准备可启动的系统备份、独立键鼠和可用的恢复环境。把下文的 `BackupDisk` 换成实际已挂载、支持 macOS 文件权限的独立备份卷。不要通过待测扩展卡连接恢复盘。逐步执行，任一步出错即停止。

```bash
KEXT=/System/Library/Extensions/IOUSBHostFamily.kext
BACKUP=/Volumes/BackupDisk/IOUSBHostFamily.original.kext
test -d /Volumes/BackupDisk && test ! -e "$BACKUP" && sudo ditto "$KEXT" "$BACKUP"
codesign --verify --deep --strict "$BACKUP"
diff -qr "$KEXT" "$BACKUP"
```

2. 确认备份有效后，按住 Command-R 启动到 macOS 恢复环境，在“实用工具”中的终端运行 `csrutil disable`，然后重新启动。详见苹果的 [SIP 配置说明](https://developer.apple.com/library/archive/documentation/Security/Conceptual/System_Integrity_Protection_Guide/ConfiguringSystemIntegrityProtection/ConfiguringSystemIntegrityProtection.html) 和 [内核扩展签名要求](https://developer.apple.com/library/archive/documentation/Security/Conceptual/System_Integrity_Protection_Guide/KernelExtensions/KernelExtensions.html)。

3. 返回仓库目录，检查脚本后执行安装。脚本不会自动更改 SIP 或重启。

```bash
csrutil status
sudo /bin/bash manage.sh install /Volumes/BackupDisk/IOUSBHostFamily.original.kext
```

4. 检查安装输出及缓存构建结果。修补后的 AppleUSBXHCI 会显示签名失效。若安装或缓存构建失败，脚本会尝试恢复原版。**如果报错、回滚失败或无法确认缓存状态，请勿重启。** 成功后手动重启，再运行 `bash manage.sh check`、`system_profiler SPUSBDataType` 和 `diskutil list external physical`。check 只验证磁盘文件和硬件，不能证明运行中的内核已加载补丁。

## 卸载和恢复 SIP

在仍关闭 SIP 的状态下，使用原始备份恢复。

```bash
sudo /bin/bash manage.sh restore /Volumes/BackupDisk/IOUSBHostFamily.original.kext
codesign --verify --deep --strict /System/Library/Extensions/IOUSBHostFamily.kext
```

确认缓存重建、原版签名检查和原版启动都成功后，进入恢复环境执行 `csrutil enable`。再次重启，用 `csrutil status` 确认 SIP 已开启。如果系统无法启动或驱动哈希已变化，请从事先准备的完整可启动备份恢复，不要强制覆盖其他系统版本的驱动。
