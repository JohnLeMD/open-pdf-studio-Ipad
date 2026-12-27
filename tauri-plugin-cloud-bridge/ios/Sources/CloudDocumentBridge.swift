// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "tauri-plugin-cloud-bridge",
    platforms: [.iOS(.v16)],
    products: [
        .library(name: "tauri-plugin-cloud-bridge", type: .static, targets: ["tauri-plugin-cloud-bridge"])
    ],
    dependencies: [
        .package(name: "Tauri", path: "../.tauri/tauri-api")
    ],
    targets: [
        .target(
            name: "tauri-plugin-cloud-bridge",
            dependencies: [.byName(name: "Tauri")],
            path: "Sources"
        )
    ]
)
