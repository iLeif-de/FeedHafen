// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "SocialCore",
    platforms: [.macOS("27.0"), .iOS("27.0")],
    products: [.library(name: "SocialCore", targets: ["SocialCore"])],
    targets: [
        .target(name: "SocialCore"),
        .testTarget(name: "SocialCoreTests", dependencies: ["SocialCore"], resources: [.copy("Fixtures")]),
    ]
)
