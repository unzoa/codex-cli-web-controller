// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "CodexWebController",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "CodexWebController", targets: ["CodexWebController"])
    ],
    targets: [
        .executableTarget(
            name: "CodexWebController",
            path: "Sources/CodexWebController"
        )
    ]
)
