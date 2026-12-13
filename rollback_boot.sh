#!/usr/bin/env bash
# 紧急回滚：手机黑屏 / 卡 fastboot 时，把 boot 分区刷回原厂。
#
# 前提：手机进 fastboot（长按电源 12 秒强关 → 音量下 + 电源 进 fastboot）
# 用法（Git Bash）:
#   bash rollback_boot.sh
set -uo pipefail
export MSYS_NO_PATHCONV=1

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ORIG="$DIR/boot_orig.img"
[ -f "$ORIG" ] || { echo "[FATAL] 缺少 $ORIG"; exit 1; }

ADB="adb"
FASTBOOT="${ADB%/adb.exe}/fastboot.exe"
[ -x "$FASTBOOT" ] || { echo "[FATAL] 找不到 fastboot: $FASTBOOT"; exit 1; }

echo "==> 检测 fastboot 设备"
"$FASTBOOT" devices
DEV=$("$FASTBOOT" devices 2>/dev/null | head -1 | cut -f1)
if [ -z "$DEV" ]; then
  echo "[FATAL] 没看到 fastboot 设备。"
  echo "  - 长按电源 12 秒强关"
  echo "  - 按住 音量下 + 电源 3 秒，看到 FASTBOOT 字样再松开"
  exit 1
fi
echo "  设备: $DEV"

echo "==> 刷回原厂 boot_orig.img"
"$FASTBOOT" flash boot "$ORIG" || { echo "[FATAL] flash 失败"; exit 1; }
echo "==> 重启"
"$FASTBOOT" reboot
echo "[OK] 已回滚并重启。开机后 uname -a 应回到原厂内核。"

echo
echo "--- 如果 fastboot 也刷不了（分区被锁），需要解锁："
echo "    fastboot oem unlock       # 会清空数据，慎用"
echo "    fastboot flashing unlock  # 部分机型"
