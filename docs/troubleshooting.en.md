# Troubleshooting

## 1. CI build fails

Read the last 100 lines of the Actions log first, then match against this table:

| Error text | Meaning | Fix |
|---|---|---|
| `fatal: could not read Username` / `curl: (35)` | failed to fetch the SukiSU source | re-run once; or point the repo URL in `kernel/setup.sh` at a reachable mirror and commit that |
| `No such file or directory: drivers/kernelsu/Kconfig` | setup.sh did not finish | look at the "集成 SukiSU Nova" step's log |
| `arch/arm64/configs/xxx_defconfig: No such file` | wrong defconfig name | confirm the file is in `configs/`; this repo uses `polaris_device_extracted.config` |
| `implicit declaration of function 'ksu_...'` | manual hooks missing (tamper not active) | confirm `enable_tamper=true` and that `used.config` has `CONFIG_KSU_TAMPER_SYSCALL_TABLE=y` |
| `error: too few arguments to function` + KSU functions | branch API does not match the kernel version | use `builtin-new`; if it still fails, pin an older SukiSU tag |
| `Segmentation fault` + `scripts/...` | host tool broken by a newer GCC | add `HOSTCFLAGS=-fcommon` to the workflow (common on Ubuntu GCC 10+) |
| `Killed` / `out of memory` | runner ran out of memory | lower the `-j` level (`nproc` → `nproc/2` or `-j4`) |

## 2. It flashes but will not boot

Triage by symptom:

1. **Completely black / no vibration** → the kernel never started: the source baseline's
   lineage does not match your ROM's kernel. Roll back, then switch to
   `LineageOS/android_kernel_xiaomi_sdm845` branch `lineage-22.2` (the only baseline this
   project verified).
2. **Stuck on the Xiaomi logo / first screen** → the kernel started but died before init:
   usually the `Image.gz` packaging parameters or an altered ramdisk. Use `repack_boot.py`
   in its default mode (no id recompute, same ramdisk); it guarantees the result is
   byte-identical to stock except for the kernel.
3. **Two vibrations then a reboot** → early panic: `adb` will not be available, so roll back
   with `fastboot`; or rebuild with `CONFIG_KSU_DEBUG=y` and see whether the next one lands
   in pstore / last_kmsg (requires `CONFIG_PSTORE`).
4. **Boots, but WLAN / touch / camera misbehave** → device-specific items missing from the
   config. **Do not** fall back to `polaris_stock_extracted.config` (its `CONFIG_CMDLINE`
   carries `ramoops_memreserve=4M` and enables `CMDLINE_EXTEND`, which changes the boot
   parameters). Instead re-export with `adb shell "zcat /proc/config.gz"` — that is the
   device's real current config.

## 3. It boots but the manager says "not installed"

```bash
adb shell su 0 id         # expect: uid=0 (context=u:r:ksu:s0)
adb shell "logcat -d | grep -iE 'ksu|kernelsu'"
```

- No ksu output in `dmesg` at all → `CONFIG_KSU` was not compiled in. Check `used.config`
  for `CONFIG_KSU=y` and that `drivers/Makefile` contains
  `obj-$(CONFIG_KSU) += kernelsu/`.
- KSU init logs present but `su` does nothing → the manager is too old or the hook is off:
  confirm `CONFIG_KSU_TAMPER_SYSCALL_TABLE=y` and upgrade the manager to the matching
  Release.
- `su` denied by SELinux (`avc: denied`) → `CONFIG_SECURITY_SELINUX=y` is already set;
  usually the hook is not active, same fix as above.

## 4. Collecting evidence (without rebooting)

```bash
adb shell dmesg > dmesg.txt
adb shell cat /proc/last_kmsg > last_kmsg.txt   # requires kernel support
adb shell "cat /sys/fs/pstore/console-ramoops*" > pstore.txt
```

## 5. Rollback

```bash
fastboot flash boot boot_orig.img
fastboot reboot
```

The stock boot is `boot_orig.img` in Releases. **Confirm you can reach fastboot first**
(power off, then Volume Down + Power) before you start flashing.
