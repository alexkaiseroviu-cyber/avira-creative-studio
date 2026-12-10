// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "AVIRAStudioCore",
    platforms: [.iOS(.v16)],
    products: [
        .library(name: "AVIRAStudioCore", targets: ["AVIRAStudioCore"])
    ],
    targets: [
        .target(name: "AVIRAStudioCore"),
        .testTarget(name: "AVIRAStudioCoreTests", dependencies: ["AVIRAStudioCore"])
    ]
)
