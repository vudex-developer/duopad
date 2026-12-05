// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "DuoPadKit",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "DuoPadKit", targets: ["DuoPadKit"])],
    targets: [
        .target(name: "DuoPadKit"),
        .testTarget(name: "DuoPadKitTests", dependencies: ["DuoPadKit"]),
    ]
)
