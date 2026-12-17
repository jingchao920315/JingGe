#!/bin/bash
# 校验新旧应用互认后再替换，首次从临时签名迁移需显式指定。
set -euo pipefail
cd "$(dirname "$0")"
src="${1:-dist/净格.app}"
dst="$HOME/Applications/净格.app"
mkdir -p "$HOME/Applications" .build
check() {
    codesign --verify --strict --deep "$1"
    test "$(plutil -extract CFBundleIdentifier raw "$1/Contents/Info.plist")" = local.jingge.redactor
}
requirement() { codesign -dr - "$1" 2>&1 | sed -n 's/^designated => //p'; }
check "$src"
new=$(requirement "$src")
[[ "$new" == *"anchor apple generic"* ]] || { echo "拒绝安装临时签名版本"; exit 1; }
if [[ -e "$dst" ]]; then
    check "$dst"
    old=$(requirement "$dst")
    if [[ -z "$old" && "${2:-}" == --migrate && "$(codesign -dv "$dst" 2>&1)" == *"Signature=adhoc"* ]]; then
        echo "首次从临时签名切换为开发签名"
    else
        [[ -n "$old" ]] || { echo "旧版是临时签名，首次迁移请指定 --migrate"; exit 1; }
        codesign -v -R="$old" "$src"
        codesign -v -R="$new" "$dst"
        echo "新旧签名要求双向验证通过"
    fi
fi
stage=$(mktemp -d "$HOME/Applications/.jingge.XXXXXX")
ditto "$src" "$stage/净格.app"
check "$stage/净格.app"
if [[ -e "$dst" ]]; then
    swift -e 'import AppKit
    let url = URL(fileURLWithPath:NSHomeDirectory()+"/Applications/净格.app")
    let apps = NSRunningApplication.runningApplications(withBundleIdentifier:"local.jingge.redactor").filter{$0.bundleURL?.path == url.path}
    for app in apps { _ = app.terminate() }
    for _ in 0..<80 where apps.contains(where:{!$0.isTerminated}) { RunLoop.current.run(until: Date(timeIntervalSinceNow:0.1)) }
    if apps.contains(where:{!$0.isTerminated}) { print("请先保存工作并退出净格，未替换旧版"); exit(1) }'
    backup=$(mktemp -d .build/backup.XXXXXX)
    mv "$dst" "$backup/净格.app"
fi
if ! mv "$stage/净格.app" "$dst"; then
    if [[ -n "${backup:-}" ]]; then mv "$backup/净格.app" "$dst"; fi
    exit 1
fi
rmdir "$stage"
check "$dst"
if [[ "${JINGGE_NO_LAUNCH:-}" != 1 ]]; then open "$dst"; fi
