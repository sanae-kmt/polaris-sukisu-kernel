# polaris SukiSU Nova kernel — Xiaomi Mi MIX 2S

Build a **SukiSU Nova** kernel for LineageOS-lineage ROMs on the **Xiaomi Mi MIX 2S**
(codename `polaris`, Snapdragon 845 / Android 15 / kernel 4.9.337), and grab a boot image
you can flash directly.

> **Prerequisite**: your phone must already boot a dynamic-partition ROM (LineageOS 22.2 /
> Project Infinity X / …). If not — stock polaris has **no super partition**, so no modern
> ROM flashes at all — start here →
> [polaris-super-partition](https://github.com/sanae-kmt/polaris-super-partition)

---

> ## ⚠️ AI-generated content notice
>
> **The documents, scripts and CI config in this repository were written mostly by an AI**
> (a model running inside DeepSeek Harness), then verified by hand on a real device.
>
> - Conclusions and commands were run on one real MIX 2S, but **that does not guarantee they hold on your unit**
> - The AI may have left stale measurements in the docs, may contradict itself, may miss edge cases
> - **Read the commands yourself before running them**, especially the writes: `sgdisk`, `dd`, `fastboot flash`
> - Issues with corrections are welcome; do not treat this as authoritative
>
> Flashing carries risk. Use at your own risk.

---

## Result

| Item | Value |
|---|---|
| Device | Xiaomi Mi MIX 2S (polaris) |
| ROM | Project Infinity X 2.6 / `infinity_polaris-userdebug 15` |
| Kernel | `4.9.337-perf+` (LineageOS 22.2 source) |
| Root | SukiSU Nova v3.0.0, `context=u:r:ksu:s0` |
| Hook | Syscall Table Tamper (the only workable route on 4.9) |

Just want the artifact → see [Releases](https://github.com/sanae-kmt/polaris-sukisu-kernel/releases):
`boot_sukisu.img`, `boot_orig.img` (for rollback) and the Manager APK.

Want to build it yourself → see [docs/操作手册.md](docs/操作手册.md) (Chinese) /
[docs/manual.en.md](docs/manual.en.md) (English).

---

## Why you must build it yourself

| Criterion | Measured on polaris | Conclusion |
|---|---|---|
| Kernel version | `4.9.337` | **Below GKI 1.0 (4.19)** — every prebuilt LKM is useless |
| `CONFIG_KPROBES` | not enabled | SukiSU `main` branch's kprobe hooks are unavailable |
| `CONFIG_KALLSYMS_ALL` | enabled | prerequisites for builtin / KPM satisfied |
| Upstream guidance | pre-4.4+ kernels must build manually | take `builtin-new` |

The only route is **the `builtin-new` branch + `CONFIG_KSU_TAMPER_SYSCALL_TABLE=y`**.
The upstream Kconfig comment says:

> Verified on 3.0 ~ 7.1. Recommended for 3.0 ~ 4.14

4.9 is right inside that range. With it enabled the syscall table swaps
`sys_execve / sys_faccessat / sys_newfstatat / sys_reboot` directly,
**skipping a pile of manual hook patches** — the smallest possible change surface.

---

## The biggest trap: source lineage

**This is where the project spent most of its time.**

The first attempt used `unknownbaka/utopia_kernel_polaris`, whose description reads
"base on MiCode's branch `dipper-q-oss`" — i.e. the **Xiaomi Android 10 OEM kernel**.
Infinity X, however, runs a **LineageOS-lineage `4.9.337-Hayasaka`**. The two do not match;
gcc and clang alike all ended on the Mi logo.

**The correct baseline:**

```
LineageOS/android_kernel_xiaomi_sdm845
branch: lineage-22.2
commit: aa8adfe9bf212c6e93238a86980b4024da4f819a
```

Switching to it worked first try. **The compiler was never the problem; the source lineage was.**

---

## Other traps

| Trap | Symptom | Fix |
|---|---|---|
| **clang on 4.9** | `arch/arm64/kernel/vdso32` fails with `assembler command failed` | use gcc (`gcc-9-aarch64-linux-gnu`) |
| **techpack elliptic** | `undefined reference to 'elliptic_data_push'` | **do not** stub out `elliptic/`. Both the implementation and its callers are gated by `CONFIG_SND_SOC_QDSP6V2`; build both or neither, leaving upstream as-is is safest |
| **duplicate dtb** | 78 dtbs in the CI artifact (stock has 26) → bootloader silently falls back to the stock kernel | strip to a pure gzip and re-run `repack_boot.py`, see manual step 5 |
| **default defconfig** | the build is a brick | you must use the real config exported by `adb shell "zcat /proc/config.gz"`; a bare `sdm845-perf_defconfig` is missing 925 items including `CONFIG_DRM_MSM`, `CONFIG_SECURE_TOUCH` and the touch drivers |
| **`LOCALVERSION_AUTO`** | the kernel string gains a `+` and vendor `.ko` vermagic no longer matches | `--disable LOCALVERSION_AUTO` before building |
| **adb/fastboot both vanish at the Mi logo** | looks like a brick | normal. The kernel dies before USB init; use Volume Down + Power to reach fastboot |

---

## File map

```
.github/workflows/build.yml        full CI (GCC toolchain, KSU integration, dtb collection, boot repack)
configs/
  polaris_device_extracted.config  the real device kernel config (from /proc/config.gz, 139 KB)
  polaris_stock_extracted.config   reference only, **do not use directly** (different CMDLINE, breaks boot args)
scripts/
  repack_boot.py                   put a new kernel back into boot.img, keeping stock ramdisk / 26 dtbs / cmdline
  ksu_config.sh                    inject KSU options into .config
vendor/
  ksu-builtin-new.tar.gz           SukiSU Nova builtin-new source (use this on 4.9)
  ksu-main.tar.gz                  main branch (needs KPROBES, useless on 4.9, reference only)
docs/
  操作手册.md                       Chinese manual: from triggering CI to flashing and verifying
  manual.en.md                     English manual (same structure)
  troubleshooting.md               symptom-based triage: build fails / won't boot / manager says not installed
  troubleshooting.en.md            English version
flash_boot_sukisu.sh               flash boot, compare sha256, auto-rollback on mismatch
rollback_boot.sh                   one-shot restore of the stock boot
```

---

## References

- [SukiSU Nova installation docs](https://sukisu.org/zh/guide/installation)
- [SukiSU Nova integration guide](https://sukisu.org/zh/guide/how-to-integrate)
- [SukiSU-Nova/SukiSU-Nova](https://github.com/SukiSU-Nova/SukiSU-Nova)
- [LineageOS/android_kernel_xiaomi_sdm845](https://github.com/LineageOS/android_kernel_xiaomi_sdm845)
- [中文原版](README.md) — Chinese original

## License

Scripts and docs are MIT. The SukiSU source under `vendor/` follows its upstream GPL-3.0.
