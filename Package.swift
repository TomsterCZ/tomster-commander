// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "TomsterCommander",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(name: "TomsterCommander", path: "Sources/TomsterCommander")
    ]
)
