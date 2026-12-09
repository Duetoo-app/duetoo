// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "TabletDisplay",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "TabletDisplay", targets: ["TabletDisplay"])
    ],
    dependencies: [],
    targets: [
        .executableTarget(
            name: "TabletDisplay",
            dependencies: [],
            path: "Sources"
        )
    ]
)
