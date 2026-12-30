// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "AimaKit",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "AimaKit", targets: ["AimaKit"]),
    ],
    targets: [
        .target(name: "AimaKit"),
        .testTarget(name: "AimaKitTests", dependencies: ["AimaKit"]),
    ]
)
