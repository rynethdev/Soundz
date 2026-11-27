// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Soundz",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "Soundz", targets: ["Soundz"])],
    targets: [
        .executableTarget(name: "Soundz")
    ]
)
