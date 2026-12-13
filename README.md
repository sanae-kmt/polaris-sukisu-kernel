# polaris SukiSU Nova kernel（小米 MIX 2S）

给 **小米 MIX 2S（codename `polaris`，骁龙 845）** 的 LineageOS 血统 ROM（Android 15 / 内核 4.9.337）
编译带 **SukiSU Nova** 的内核，并提供可直接刷的 boot 镜像。

> **前提**：你的手机已经是能开机的动态分区系统（LineageOS 22.2 / Project Infinity X 等）。
> 如果还没做到（原厂 polaris **没有 super 分区**，现代 ROM 全都刷不进），先看 →
> [polaris-super-partition](https://github.com/sanae-kmt/polaris-super-partition)

---

> ## ⚠️ AI 生成声明
>
> **本仓库的文档、脚本、CI 配置主要由 AI（DeepSeek Harness 中的模型）编写**，由人手在真机上验证。
>
> - 结论和命令都在一台真实的 MIX 2S 上跑通过，但**不代表在你的设备上一定成立**
> - AI 可能把旧版本的实测数据留在文档里、可能前后矛盾、可能漏掉边界情况
> - **照做之前请自己读一遍命令**，尤其是 `sgdisk`、`dd`、`fastboot flash` 这类写操作
> - 发现错误欢迎提 Issue，别当成权威文档照抄
>
> 刷机有风险，责任自负。

---

## 成果

| 项目 | 值 |
|---|---|
| 设备 | Xiaomi Mi MIX 2S (polaris) |
| ROM | Project Infinity X 2.6 / `infinity_polaris-userdebug 15` |
| 内核 | `4.9.337-perf+`（LineageOS 22.2 源码） |
| Root | SukiSU Nova v3.0.0，`context=u:r:ksu:s0` |
| 钩子 | Syscall Table Tamper（4.9 唯一可行方式） |

直接想要成品 → 看 [Releases](https://github.com/sanae-kmt/polaris-sukisu-kernel/releases)，
里面有 `boot_sukisu.img`、`boot_orig.img`（回滚用）和 Manager APK。

想自己编 → 看 [docs/操作手册.md](docs/操作手册.md)。

---

## 为什么必须自己编译

| 判据 | polaris 实测值 | 结论 |
|---|---|---|
| 内核版本 | `4.9.337` | **低于 GKI 1.0（4.19）**，预编译 LKM 全部用不了 |
| `CONFIG_KPROBES` | 未开启 | SukiSU `main` 分支的 kprobe hook 不可用 |
| `CONFIG_KALLSYMS_ALL` | 已开启 | builtin / KPM 的前提满足 |
| 官方指引 | 4.4+ 传统内核需手动编译 | 走 `builtin-new` |

只能用 **`builtin-new` 分支 + `CONFIG_KSU_TAMPER_SYSCALL_TABLE=y`**。官方 Kconfig 注释原话：

> Verified on 3.0 ~ 7.1. Recommended for 3.0 ~ 4.14

4.9 正好在范围内，开启后 syscall 表直接替换 `sys_execve / sys_faccessat / sys_newfstatat / sys_reboot`，
**可以跳过一堆手动 hook 补丁**，改动面最小。

---

## 最大的坑：源码血统

**这是整个项目耗时最久的地方。**

一开始用 `unknownbaka/utopia_kernel_polaris`，它的 description 写着「base on MiCode's branch `dipper-q-oss`」
—— 也就是**小米 Android 10 OEM 内核**。而 Infinity X 跑的是 **LineageOS 血统的 `4.9.337-Hayasaka`**。
两者不配套，gcc、clang 换着试全都卡 Mi logo。

**正确的基线：**

```
LineageOS/android_kernel_xiaomi_sdm845
分支: lineage-22.2
commit: aa8adfe9bf212c6e93238a86980b4024da4f819a
```

换过去之后一次通过。**编译器从来不是问题，源码血统才是。**

---

## 其它必踩的坑

| 坑 | 现象 | 解法 |
|---|---|---|
| **clang 编 4.9** | `arch/arm64/kernel/vdso32` 报 `assembler command failed` | 用 gcc（`gcc-9-aarch64-linux-gnu`） |
| **techpack elliptic** | `undefined reference to 'elliptic_data_push'` | **不要**停编 `elliptic/`。实现和调用方都受 `CONFIG_SND_SOC_QDSP6V2` 控制，要么都编要么都不编，保持上游原样最稳 |
| **dtb 重复** | CI 产物里 78 个 dtb（原厂 26 个）→ bootloader 静默回退原厂内核 | 剥出纯 gzip 再 `repack_boot.py`，见操作手册第 5 步 |
| **用默认 defconfig** | 编出来是砖 | 必须用 `adb shell "zcat /proc/config.gz"` 导出的真实配置；纯 `sdm845-perf_defconfig` 缺 `CONFIG_DRM_MSM`、`CONFIG_SECURE_TOUCH`、触摸驱动等 925 项 |
| **`LOCALVERSION_AUTO`** | 内核串多一个 `+`，vendor `.ko` vermagic 对不上 | 编前 `--disable LOCALVERSION_AUTO` |
| **卡 Mi logo 时 adb/fastboot 全消失** | 以为变砖了 | 正常。内核在 USB 初始化前就挂了，靠「音量下+电源」进 fastboot |

---

## 文件清单

```
.github/workflows/build.yml        全套 CI（GCC 工具链、KSU 集成、dtb 收集、boot 重组）
configs/
  polaris_device_extracted.config  设备真实内核配置（从 /proc/config.gz 导出，139 KB）
  polaris_stock_extracted.config   参考用，**不要直接用**（CMDLINE 不同，会改坏启动参数）
scripts/
  repack_boot.py                   把内核重新塞进 boot.img，保留原厂 ramdisk / 26 个 dtb / cmdline
  ksu_config.sh                    往 .config 注入 KSU 选项
vendor/
  ksu-builtin-new.tar.gz           SukiSU Nova builtin-new 源码（4.9 用这个）
  ksu-main.tar.gz                  main 分支（需要 KPROBES，4.9 用不了，仅参考）
docs/
  操作手册.md                      中文：从触发 CI 到刷入验证的完整步骤
  manual.en.md                     English twin of the same manual
  troubleshooting.md               按现象分诊：编不过 / 刷完不开机 / 管理器显示未安装
  troubleshooting.en.md            English twin
flash_boot_sukisu.sh               刷 boot 并自动比对 sha256，失败自动回滚
rollback_boot.sh                   一键恢复原厂 boot
```

---

## 参考

- [SukiSU Nova 安装文档](https://sukisu.org/zh/guide/installation)
- [SukiSU Nova 集成指导](https://sukisu.org/zh/guide/how-to-integrate)
- [SukiSU-Nova/SukiSU-Nova](https://github.com/SukiSU-Nova/SukiSU-Nova)
- [LineageOS/android_kernel_xiaomi_sdm845](https://github.com/LineageOS/android_kernel_xiaomi_sdm845)
- [English README](README.en.md) — English translation of this page

## 许可

脚本与文档 MIT。`vendor/` 下的 SukiSU 源码遵循其上游 GPL-3.0。
