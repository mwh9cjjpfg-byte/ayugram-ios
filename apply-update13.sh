#!/bin/bash
# Запускать в ~/ayu (корень репозитория ayugram-ios), патч лежит рядом со скриптом или в текущей папке.
set -e
PATCH="$(dirname "$0")/ayu-update13.patch"
[ -f "$PATCH" ] || PATCH="./ayu-update13.patch"
git apply --check "$PATCH" || { echo "Патч не применяется: убедись, что в репозитории update12 (git log -1) и нет лишних правок"; exit 1; }
git apply --index --whitespace=nowarn "$PATCH"
git commit -q -m "update13: regex filter, profile v2 (ID, masked number, AyuGram row), view-once in gallery, keep-deleted per chat type"
echo "Готово. Теперь: git push"
