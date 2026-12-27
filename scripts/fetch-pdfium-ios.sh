#!/usr/bin/env bash
set -euo pipefail

DEST_DIR="src-tauri/vendor/pdfium-ios"
ARCHIVE_URL="https://github.com"

mkdir -p "$DEST_DIR"
echo "Downloading latest arm64 iOS PDFium binary..."
curl -fL "$ARCHIVE_URL" -o /tmp/pdfium-ios-device-arm64.tgz

tar -xzf /tmp/pdfium-ios-device-arm64.tgz -C "$DEST_DIR"
rm -f /tmp/pdfium-ios-device-arm64.tgz

echo "PDFium extracted to $DEST_DIR"
ls -la "$DEST_DIR/lib"
