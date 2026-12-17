#!/bin/bash
# 独立、显式的设备检查。常规回归与发布版不执行此脚本。
set -euo pipefail
cd "$(dirname "$0")"
case "${1:-}" in
    --scroll) echo "在测试窗口自动滚动并拼接，权限足够时再测试独立进程" ;;
    --pip) echo "对测试窗口进行短时摄像头画中画及麦克风实录，检查后删除" ;;
    --external-pip) echo "仅在独立测试窗口区域实录摄像头和麦克风，请勿在录制期间切换窗口" ;;
    --mic) echo "选定默认麦克风短时实录，检查暂停与恢复后删除" ;;
    *) echo "请选择 --scroll、--pip、--external-pip 或 --mic"; exit 1 ;;
esac
mkdir -p .build
dir=$(mktemp -d "$PWD/.build/live.XXXXXX")
b="$dir/净格.app"
mkdir -p "$b/Contents/MacOS" "$b/Contents/Resources"
cp Resources/Info.plist "$b/Contents/"
cp Sources/JingGe/Assets/Croc.png "$b/Contents/Resources/"
swiftc -parse-as-library -D FIXTURE Tests/Fixture.swift -o "$b/Contents/Resources/Fixture"
swiftc Sources/JingGe/[A-Z]*.swift Tests/Fixture.swift Tests/Live.swift -o "$b/Contents/MacOS/JingGe"
./sign.sh "$b"
open -n -W --stdout "$dir/result.log" --stderr "$dir/errors.log" "$b" --args "$1"
cat "$dir/result.log"
grep -q '实测通过' "$dir/result.log"
