#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
SOURCES_DIR="${PROJECT_DIR}/Sources"
RESOURCES_DIR="${PROJECT_DIR}/Resources"
BUILD_DIR="${PROJECT_DIR}/build"
APP_BUNDLE="${BUILD_DIR}/PhotoPro.app"
MACOS_DIR="${APP_BUNDLE}/Contents/MacOS"
BUNDLE_RESOURCES_DIR="${APP_BUNDLE}/Contents/Resources"

echo "[PhotoPro] Uygulama ikonu üretiliyor..."
/usr/bin/python3 "${SCRIPT_DIR}/generate-icon.py"

echo "[PhotoPro] Uygulama paketi hazırlanıyor: ${APP_BUNDLE}"
rm -rf "${APP_BUNDLE}"
mkdir -p "${MACOS_DIR}" "${BUNDLE_RESOURCES_DIR}"

echo "[PhotoPro] Swift kaynakları Metal & Vision ile derleniyor..."
mkdir -p /tmp/photopro-module-cache
swiftc \
  -swift-version 5 \
  -O \
  -target arm64-apple-macosx14.0 \
  -module-cache-path /tmp/photopro-module-cache \
  "${SOURCES_DIR}"/*.swift \
  -framework AppKit \
  -framework SwiftUI \
  -framework CoreImage \
  -framework Metal \
  -framework Vision \
  -framework ImageIO \
  -framework UniformTypeIdentifiers \
  -o "${MACOS_DIR}/PhotoPro"

cp "${RESOURCES_DIR}/Info.plist" "${APP_BUNDLE}/Contents/Info.plist"
cp "${RESOURCES_DIR}/AppIcon.icns" "${BUNDLE_RESOURCES_DIR}/AppIcon.icns"

echo "[PhotoPro] Paket ad-hoc imzalanıyor..."
codesign --force --deep --sign - "${APP_BUNDLE}"
codesign --verify --deep --strict --verbose=2 "${APP_BUNDLE}"

echo "[PhotoPro] Derleme tamamlandı: ${APP_BUNDLE}"
