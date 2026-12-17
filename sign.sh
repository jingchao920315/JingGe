#!/bin/bash
# 使用本机开发身份，避免每次重建后系统将净格视为新程序。
set -euo pipefail
bundle="${1:?缺少应用路径}"
ids=$(security find-identity -v -p codesigning | awk '/"Apple Development:|"Developer ID Application:/ {print $2}')
identity=${JINGGE_SIGN_ID:-}
if [[ -z "$identity" ]]; then
    if [[ $(printf '%s\n' "$ids" | grep -c '^[0-9A-F]\{40\}$' || true) != 1 ]]; then
        echo "请通过 JINGGE_SIGN_ID 指定有效的开发证书 SHA-1，已停止以免更换签名身份。" >&2
        exit 1
    fi
    identity="$ids"
fi
printf '%s\n' "$ids" | grep -Fxq "$identity" || { echo "签名身份无效"; exit 1; }
codesign --force --timestamp=none --sign "$identity" "$bundle"
codesign --verify --deep --strict "$bundle"
