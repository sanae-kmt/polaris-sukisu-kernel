#!/usr/bin/env bash
# 一条命令把准备好的仓库推上 GitHub。
# 用法（Git Bash）:
#   bash push_to_github.sh https://github.com/<你的用户名>/sukisu-polaris.git
set -euo pipefail

REMOTE_URL="${1:?用法: bash push_to_github.sh https://github.com/<用户名>/<仓库>.git}"

cd "$(dirname "${BASH_SOURCE[0]}")"

echo "==> 目标仓库: $REMOTE_URL"
echo

# 自检：关键文件必须都在，否则 CI 一定跑不起来
for f in boot.img configs/polaris_device_extracted.config vendor/ksu-src.tar.gz \
         .github/workflows/build.yml scripts/repack_boot.py; do
  [ -e "$f" ] || { echo "[FATAL] 缺少 $f，先别推"; exit 1; }
done
echo "[OK] 5 个关键文件齐全"

# 自检：vendor 不能被 .gitignore 吃掉
git init -q 2>/dev/null || true
if git check-ignore -q vendor/ksu-src.tar.gz; then
  echo "[FATAL] vendor/ksu-src.tar.gz 被 .gitignore 忽略了，CI 会找不到源码"
  exit 1
fi
echo "[OK] vendor 会被提交"

# 自检：YAML 能解析
python - <<'PY' || { echo "[FATAL] workflow YAML 解析失败"; exit 1; }
import yaml
d = yaml.safe_load(open('.github/workflows/build.yml', encoding='utf-8'))
k = [x for x in d if isinstance(x, bool)][0]   # PyYAML 把 on: 解析成 True
n = len(d['jobs']['build']['steps'])
i = len(d[k]['workflow_dispatch']['inputs'])
assert n >= 13 and i >= 17, (n, i)
print(f"[OK] workflow: {i} 个输入参数, {n} 个 step")
PY

echo
echo "==> 提交"
git add -A
git commit -m "polaris: SukiSU Nova build (device config + vendored source)" || echo "(没有新改动，跳过 commit)"
git branch -M main

if git remote get-url origin >/dev/null 2>&1; then
  git remote set-url origin "$REMOTE_URL"
else
  git remote add origin "$REMOTE_URL"
fi

echo
echo "==> 推送（64MB 的 boot.img，可能要几分钟）"
git push -u origin main

echo
echo "[OK] 推完了。打开："
echo "  ${REMOTE_URL%.git}/actions"
echo "  左边点 build-sukisu-polaris → 右边 Run workflow → 参数照 操作清单.md 第三节第 2 步填"
