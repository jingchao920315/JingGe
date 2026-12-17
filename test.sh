#!/bin/bash
set -eu
cd "$(dirname "$0")"
mkdir -p .build
./mp3-tools.sh
swiftc -O Sources/JingGe/Raster.swift Tests/PixelTests.swift -o .build/pixel-tests
.build/pixel-tests
swiftc -O -g Sources/JingGe/[A-Z]*.swift Tests/Advanced.swift Tests/ScreenCheck.swift Tests/Features.swift Tests/Workflow.swift -o .build/workflow
.build/workflow
