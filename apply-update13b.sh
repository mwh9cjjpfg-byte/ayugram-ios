#!/bin/bash
# Запускать в ~/ayu (корень репозитория ayugram-ios), патч лежит рядом со скриптом или в текущей папке.
set -e
PATCH="$(dirname "$0")/ayu-update13b.patch"
[ -f "$PATCH" ] || PATCH="./ayu-update13b.patch"
git apply --check "$PATCH" || { echo "Патч не применяется: убедись, что в репозитории update13 (git log -1) и нет лишних правок"; exit 1; }
git apply --index --whitespace=nowarn "$PATCH"
git commit -q -m "update13b: keep /Applications/Xcode.app for dav1d in workflow"
echo "Готово. Теперь: git push"
