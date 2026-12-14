#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
SOURCE_APP="${PROJECT_DIR}/build/PhotoPro.app"
DEST_APP="/Applications/PhotoPro.app"

if [ ! -d "${SOURCE_APP}" ]; then
  echo "Hata: Derlenmiş uygulama bulunamadı (${SOURCE_APP}). Önce Scripts/build-app.sh çalıştırın." >&2
  exit 1
fi

rm -rf "${DEST_APP}"
cp -R "${SOURCE_APP}" "${DEST_APP}"
codesign --verify --deep --strict "${DEST_APP}"

echo "PhotoPro başarıyla kuruldu: ${DEST_APP}"
