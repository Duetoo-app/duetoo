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
        .target(
            name: "DuetooCore",
            path: "Sources/DuetooCore"
        ),
        .executableTarget(
            name: "TabletDisplay",
            dependencies: ["DuetooCore"],
            path: "Sources/TabletDisplay"
        ),
        .testTarget(
            name: "DuetooCoreTests",
            dependencies: ["DuetooCore"],
            path: "Tests/DuetooCoreTests"
        )
    ]
)
