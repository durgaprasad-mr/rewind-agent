// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "rewind-linux-slice",
    platforms: [
        .macOS(.v14),
    ],
    products: [],
    targets: [
        .target(
            name: "SwarmPlanSlice",
            path: "Sources"
        ),
    ]
)
