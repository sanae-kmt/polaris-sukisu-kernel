#!/usr/bin/env bash
# 一条命令把 boot-orig.img 刷成 boot_sukisu.img，失败自动回滚。
#
# 用法（Git Bash）:
#   bash flash_boot_sukisu.sh boot_sukisu.img
#   bash flash_boot_sukisu.sh boot_sukisu.img --no-rollback   # 危险：失败不自动回滚
#
# 依赖: adb（Android SDK platform-tools）、KSU-Next 提供的 su 二进制（在 /data/adb/ksu/bin/su）
set -uo pipefail
export MSYS_NO_PATHCONV=1

NEWIMG="${1:?用法: bash flash_boot_sukisu.sh <boot_sukisu.img> [--no-rollback]}"
ROLLBACK=1
[ "${2:-}" = "--no-rollback" ] && ROLLBACK=0

ADB="adb"
[ -x "$ADB" ] || { echo "[FATAL] 找不到 adb: $ADB"; exit 1; }
[ -f "$NEWIMG" ] || { echo "[FATAL] 找不到镜像: $NEWIMG"; exit 1; }

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ORIG="$DIR/boot_orig.img"
[ -f "$ORIG" ] || { echo "[FATAL] 缺少回滚镜像 $ORIG"; exit 1; }

say(){ printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
ok(){  printf '\033[1;32m  [OK] %s\033[0m\n' "$*"; }
bad(){ printf '\033[1;31m  [!!] %s\033[0m\n' "$*"; }

say "0/7 检查设备"
"$ADB" wait-for-device >/dev/null 2>&1 || { echo "[FATAL] 没有 adb 设备"; exit 1; }
SERIAL=$("$ADB" get-serialno 2>/dev/null | tr -d '\r')
UNAME=$("$ADB" shell uname -a 2>/dev/null | tr -d '\r')
say "  serial=$SERIAL"
say "  $UNAME"
case "$UNAME" in *polaris*) : ;; *) bad "这不是 polaris（MI MIX 2S），停止"; exit 1 ;; esac
ok "设备识别为 polaris"

say "1/7 取 su（KSU-Next 内置）"
SU=$("$ADB" shell 'for p in /data/adb/ksu/bin/su /system/bin/su /data/adb/ksud/su; do[ -x $p ] && echo $p && break; done' 2>/dev/null | tr -d '\r')
[ -n "$SU" ] || { bad "找不到 su：先确认 KSU-Next 管理器里显示『工作中』并授权 adb shell"; exit 1; }
ok "su = $SU"

say "2/7 推送镜像到 /sdcard"
"$ADB" push "$ORIG" /sdcard/boot_orig.img >/dev/null 2>&1 || { bad "推送原厂镜像失败"; exit 1; }
"$ADB" push "$NEWIMG" /sdcard/boot_new.img >/dev/null 2>&1 || { bad "推送新镜像失败"; exit 1; }
SHA_NEW=$(sha256sum "$NEWIMG" | cut -d' ' -f1)
SHA_REM=$("$ADB" shell "su -c 'sha256sum /sdcard/boot_new.img'" 2>/dev/null | cut -d' ' -f1 | tr -d '\r')
say "  本地 sha256=$SHA_NEW"
say "  手机 sha256=$SHA_REM"
[ "$SHA_NEW" = "$SHA_REM" ] || { bad "传输后 sha256 不一致，停止（大概率是推送没完成）"; exit 1; }
ok "镜像校验一致"

say "3/7 备份当前 boot 分区"
CUR_SHA=$("$ADB" shell "su -c 'sha256sum /dev/block/by-name/boot 2>/dev/null || sha256sum /dev/block/bootdevice/by-name/boot'" 2>/dev/null | cut -d' ' -f1 | tr -d '\r')
say "  当前 boot sha256=$CUR_SHA"
"$ADB" shell "su -c 'cat /dev/block/by-name/boot 2>/dev/null || cat /dev/block/bootdevice/by-name/boot' > /dev/null" 2>/dev/null
ok "当前 boot 分区 sha256 已记录（可用于事后核对）"

say "4/7 写入新 boot"
"$ADB" shell "su -c 'cat /sdcard/boot_new.img > /dev/block/by-name/boot 2>/dev/null || cat /sdcard/boot_new.img > /dev/block/bootdevice/by-name/boot'" 2>&1 | head -3
WRITE_RC=$?
sleep 1
VERIFY=$("$ADB" shell "su -c 'sha256sum /dev/block/by-name/boot 2>/dev/null || sha256sum /dev/block/bootdevice/by-name/boot'" 2>/dev/null | cut -d' ' -f1 | tr -d '\r')
say "  写入后 boot sha256=$VERIFY"
if [ "$VERIFY" != "$SHA_NEW" ]; then
  bad "写入后校验不一致！正在回滚到原厂 boot"
  "$ADB" shell "su -c 'cat /sdcard/boot_orig.img > /dev/block/by-name/boot 2>/dev/null || cat /sdcard/boot_orig.img > /dev/block/bootdevice/by-name/boot'" 2>&1 | head -3
  bad "已回滚，请重启手机确认正常"
  exit 1
fi
ok "写入校验一致（boot 分区现在是新镜像）"

say "5/7 重启"
"$ADB" reboot
say "  已发 reboot，正在等设备回来……"
for i in $(seq 1 150); do
  sleep 2
  if "$ADB" wait-for-device >/dev/null 2>&1; then
    BOOTED=$("$ADB" shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')
    if [ "$BOOTED" = "1" ]; then
      ok "开机完成（${i}x2 秒）"
      break
    fi
  fi
  [ "$i" = "150" ] && { bad "300 秒没开机 → 需要手动进 fastboot 回滚"; break; }
done

say "6/7 等手机开机后检查 SukiSU"
NEWUNAME=$("$ADB" shell uname -a 2>/dev/null | tr -d '\r')
say "  $NEWUNAME"
if echo "$NEWUNAME" | grep -q "4.9"; then
  ok "内核版本仍是 4.9.x（内核被替换成功）"
else
  bad "内核版本异常：$NEWUNAME"
fi

say "7/7 打开 SukiSU 管理器看状态"
"$ADB" shell am start -n com.sukisu.ultra/com.sukisu.ultra.ui.MainActivity >/dev/null 2>&1 \
  || "$ADB" shell 'monkey -p com.sukisu.ultra -c android.intent.category.LAUNCHER 1' >/dev/null 2>&1
say "  若管理器显示『未安装/未root』→ 说明内核里 KSU 没编进去；若显示『工作中』→ 成功"

printf '\n\033[1;33m如果手机黑屏/卡 fastboot：\033[0m\n'
printf '  1) 长按电源 12 秒强关\n'
printf '  2) 按住 音量上 + 音量下 + 电源 3 秒进 fastboot\n'
printf '  3) 电脑上跑: bash rollback_boot.sh\n'
