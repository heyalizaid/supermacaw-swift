// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "SuperMacaw",
    platforms: [.iOS(.v15), .macOS(.v12)],
    products: [.library(name: "SuperMacaw", targets: ["SuperMacaw"])],
    targets: [
        .target(name: "SuperMacaw", resources: [.copy("PrivacyInfo.xcprivacy")]),
        .testTarget(name: "SuperMacawTests", dependencies: ["SuperMacaw"])
    ]
)
