#!/usr/bin/env bash
# NEXUS — رفع الشغل المحفوظ (commits) على GitHub، بعد فحص.
#
# الاستعمال (من أي مكان):
#   bash tool/push.sh            ← فحص + رفع
#   bash tool/push.sh --rules    ← فحص + رفع + نشر قواعد Firestore
#
# ما بيرفع إذا:
#   • في تعديلات مش محفوظة بـ commit (عشان ما يطلع نص شغل)،
#   • أو flutter analyze لقى أخطاء (errors). التنبيهات (warnings/infos) ما بتوقفه.

set -euo pipefail
cd "$(dirname "$0")/.."

echo "== الفرع: $(git rev-parse --abbrev-ref HEAD)"

if [ -n "$(git status --porcelain --untracked-files=no)" ]; then
  echo "في ملفات متعدّلة ومش محفوظة بـ commit:"
  git status --short --untracked-files=no
  echo "وقفت — ما رفعت شي."
  exit 1
fi

git fetch --quiet origin || true
PENDING="$(git log --oneline origin/master..HEAD 2>/dev/null || true)"
if [ -z "$PENDING" ]; then
  echo "ما في شي جديد للرفع — GitHub محدّث."
else
  echo "== رح ينرفع:"
  echo "$PENDING"
fi

echo "== flutter analyze (الأخطاء بس بتوقف)"
if ! flutter analyze --no-fatal-infos --no-fatal-warnings; then
  echo "في أخطاء — ما رفعت. ابعتلي الناتج."
  exit 1
fi

if [ -n "$PENDING" ]; then
  git push origin master
  echo "== تم الرفع على GitHub."
fi

if [ "${1:-}" = "--rules" ]; then
  echo "== نشر قواعد Firestore"
  firebase deploy --only firestore:rules
fi

echo "== خلصت."
