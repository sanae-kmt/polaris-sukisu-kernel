# Manual

From zero to a running kernel: build a SukiSU-patched kernel on GitHub Actions for the
MIX 2S (polaris) and flash it.

> **Prerequisite**: your phone must already boot a dynamic-partition ROM (LineageOS /
> Infinity X / …). If not, see the "first step: convert the static layout to dynamic
> partitions" section in the root README.

---

## Step 1: Fork or copy this repository

```bash
git clone https://github.com/<your-user>/polaris-sukisu-kernel.git
cd polaris-sukisu-kernel
```

Using the original repository directly will not work: GitHub Actions cannot be triggered
in someone else's repository, so you need your own copy.

---

## Step 2: Confirm the vendor source tarballs are present

```bash
ls -lh vendor/
# ksu-builtin-new.tar.gz   required on a 4.9 kernel
# ksu-main.tar.gz          needs CONFIG_KPROBES, useless on 4.9, reference only
```

CI reads `vendor/ksu-builtin-new.tar.gz` instead of downloading it, so a flaky upstream
cannot break the build.

---

## Step 3: Trigger the build

Repository page → **Actions** → `build-sukisu-polaris` on the left → **Run workflow**.

Use these values:

| Input | Value | Notes |
|---|---|---|
| `kernel_repo` | `LineageOS/android_kernel_xiaomi_sdm845` | **do not change**, the only verified baseline |
| `kernel_branch` | `lineage-22.2` | corresponds to Android 15 |
| `defconfig` | `polaris_device_extracted.config` | the real device config |
| `config_source` | `extracted` | use the file above, not one from the source tree |
| `ksu_source` | `tarball` | use `vendor/ksu-builtin-new.tar.gz` |
| `ksu_setup_arg` | `builtin-new` | mandatory on 4.9 |
| `dtb_mode` | `auto` | collect the dtbs and splice them onto the kernel |
| `toolchain` | `gcc` | **clang will not work**, 4.9's vdso32 assembly fails |
| `compile_mode` | `full` | no `-Werror`, keeps the noise down |
| `localversion` | *(empty)* | let the tree decide unless you have a reason |
| `enable_ksu` | `true` | |
| `enable_tamper` | `true` | on 4.9 this is what skips all the manual hooks |
| `enable_susfs` / `enable_kpm` | `false` | leave off on 4.9 |
| `enable_xiaomi_touch` / `enable_miui_touch_force` / `enable_wakelock` | `false` | LineageOS source already has these; porting them again conflicts |
| `enable_relaxed_modules` | `true` | only needed if you load out-of-tree modules |
| `repack_boot` | `true` | let CI assemble a flashable boot |

A full build takes roughly **25–30 minutes** (one measured run; treat it as an estimate).

---

## Step 4: Collect the artifacts

When the build finishes, **Artifacts** → download `kernel-artifacts` and unzip:

```
Image                 raw kernel
Image.gz              gzip-compressed kernel
boot_sukisu.img       boot assembled by CI (dtb count may be wrong, see step 5)
used.config           the config actually in effect; check this first when something breaks
utsrelease.h          kernel version string
build.log             full log
polaris-*.dtb         device trees
```

---

## Step 5: Build a flashable boot

**Do not skip this step.** The `boot_sukisu.img` CI assembles may have the wrong number of
dtbs (78 was observed, while stock has 26). With a structurally wrong kernel segment the
bootloader **silently falls back to the stock kernel** — it boots fine, but `uname -a`
never changes.

Rebuild it with the bundled script:

```bash
# 1) get a copy of the stock boot (boot_orig.img from Releases, or dump your own)
# 2) strip the pure gzip kernel out of the CI artifact
python3 - <<'EOF'
import struct
boot = open('boot_sukisu.img','rb').read()
ks   = struct.unpack_from('<I', boot, 8)[0]
seg  = boot[4096:4096+ks]
gz   = seg[:seg.find(bytes.fromhex('d00dfeed'))]   # everything before the first dtb is the raw gzip stream
open('pure.gz','wb').write(gz)
print('gz =', len(gz))
EOF

# 3) hand it to repack_boot.py, which splices the stock 26 dtbs back on
python3 scripts/repack_boot.py \
    --boot boot_orig.img \
    --image pure.gz \
    --out boot_final.img \
    --recompute-id
```

Expected output:

```
[+] 已写出 boot_final.img ... sha256=...
[+] 校验通过: header_v1 page=4096 kernel=... ramdisk=... second=0 dtbo=... dtb=0
[OK] 校验通过：内核 gzip ... + dtb 拼接段 ...，ramdisk/cmdline/地址与原厂一致，仅内核被替换
```

If you see `!! 校验失败`, stop and do not flash.

---

## Step 6: Flash

**Dry run first** — this only loads the image into RAM and writes nothing, so a bad image
is undone by a reboot:

```bash
adb reboot bootloader
fastboot devices                  # a serial number must appear
fastboot boot boot_final.img      # boot only, does not write flash
```

After roughly 30 seconds `adb devices` should see the phone and `uname -a` should show the
new version. Only then flash for real:

```bash
adb reboot bootloader
fastboot flash boot boot_final.img
fastboot reboot
```

The first boot after flashing takes 1–3 minutes. **Do not hold the power button.**

---

## Step 7: Install the manager and verify

Download `SukiSU_Nova_v3.0.0_*.apk` from Releases and install it (the Manager version must
match the kernel's uapi).

The home screen should show **Working / Built-in** along with:

- Kernel version: `4.9.337-perf+`
- Full kernel version: `v3.0.0-aa8adfe9@lineage-22.2`
- Hook type: **Syscall Table Tamper**

Verify root:

```bash
adb shell su 0 id
# expect: uid=0(root) gid=0(root) ... context=u:r:ksu:s0
```

> **Trap**: `context=u:r:ksu:s0` is the proof that KernelSU actually took over. If `su`
> reports `setgid failed: Operation not permitted`, you are hitting the ROM's old su
> binary rather than KSU's. Grant shell (or the relevant app) superuser access in the
> Manager.

---

## Step 8: Rollback (30 seconds)

```bash
fastboot flash boot boot_orig.img
fastboot reboot
```

`boot_orig.img` is in Releases. **Confirm you can reach fastboot first** (power off, then
Volume Down + Power).

A completely black screen where neither adb nor fastboot sees the device is **expected** —
the kernel died before USB init, so the physical key combo is the only way in.

Symptom-based triage: [troubleshooting.md](troubleshooting.md).

---

## Known limitations

- **`LOCALVERSION_AUTO`**: if the source tree has uncommitted changes at build time the
  kernel string gains a trailing `+` (becoming `4.9.337-perf+`), and vendor out-of-tree
  `.ko` modules (camera, some WiFi drivers) will no longer match vermagic. CI disables it.
- **4.9 cannot do KPM / SUSFS**: both need 5.10+. Not offered here.
- **This configuration is polaris-only**: another SDM845 model needs its own exported
  config and fresh dtb validation.
