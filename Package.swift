// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "JingGe",
    platforms: [.macOS(.v14)],
    targets: [.executableTarget(name: "JingGe", resources: [.process("Assets")])]
)
