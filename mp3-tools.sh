#!/bin/bash
# 使用 Homebrew 校验的独立编码器及其运行库，放在本项目的构建目录内。
set -eu
cd "$(dirname "$0")"
export HOMEBREW_NO_AUTO_UPDATE=1
out=.build/MP3
if [ -x "$out/lame" ] && "$out/lame" --version >/dev/null 2>&1; then exit 0; fi
mkdir -p "$out" .build/tools
for pkg in lame mpg123; do
    if ! test -d ".build/tools/$pkg"; then
        brew fetch "$pkg"
        tar -xzf "$(brew --cache "$pkg")" -C .build/tools
    fi
    cp .build/tools/"$pkg"/*/COPYING "$out/$pkg-COPYING.txt"
done
cp .build/tools/lame/*/LICENSE "$out/lame-LICENSE.txt"
cp .build/tools/lame/*/bin/lame .build/tools/lame/*/lib/libmp3lame.0.dylib .build/tools/mpg123/*/lib/libmpg123.0.dylib "$out/"
for f in "$out/"*.dylib "$out/lame"; do
    chmod u+w "$f"
    for lib in $(otool -L "$f" | awk '/@@HOMEBREW/{print $1}'); do
        install_name_tool -change "$lib" "@loader_path/$(basename "$lib")" "$f"
    done
    if [[ "$f" == *.dylib ]]; then install_name_tool -id "@loader_path/$(basename "$f")" "$f"; fi
    codesign --force -s - "$f"
done
"$out/lame" --version
