#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(git rev-parse --show-toplevel 2>/dev/null)" || {
  echo "Ошибка: запусти скрипт из папки Git-репозитория AyuGram."
  exit 1
}

cd "$REPO_ROOT"

PATCH_FILE="$SCRIPT_DIR/ayu-visual-message-editor.patch"

echo "Проверяю, применим ли патч..."
git apply --check "$PATCH_FILE"

echo "Проверка пройдена. Применяю патч..."
git apply "$PATCH_FILE"

echo
echo "Готово. Изменённые файлы:"
git status --short
echo
echo "Теперь загрузи изменения в свою ветку GitHub и запусти GitHub Actions."
