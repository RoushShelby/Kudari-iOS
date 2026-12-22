// swift-tools-version:5.9
import PackageDescription

// Driving rules with no iPhone code in them, so they can be tested on any machine.
let package = Package(
    name: "KudariCore",
    platforms: [.iOS(.v13), .macOS(.v12)],
    products: [.library(name: "KudariCore", targets: ["KudariCore"])],
    targets: [
        .target(name: "KudariCore"),
        .testTarget(name: "KudariCoreTests", dependencies: ["KudariCore"])
    ]
)
