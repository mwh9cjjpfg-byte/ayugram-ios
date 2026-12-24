#!/bin/bash
# Запускать в ~/ayu (репозиторий на update13b). Патч лежит рядом со скриптом.
set -e
HERE="$(cd "$(dirname "$0")" && pwd)"
PATCH="$HERE/ayu-remove-nft.patch"
git apply --check "$PATCH" || { echo "Патч не применяется: нужен репозиторий на update13b (git log -1 должен показать update13b)"; exit 1; }
git apply --index --whitespace=nowarn "$PATCH"
git commit -q -m "Remove visual NFT"
echo "Готово. Теперь: git push"
