// swift-tools-version: 5.7
// Axiom's macOS package adapter for pinned SwiftMath 1.8.1 with recorded local patches.
// The upstream manifest is retained in Upstream/Package.swift; see README.axiom.md.
import PackageDescription

let package = Package(
    name: "SwiftMath",
    platforms: [.macOS("12.0")],
    products: [.library(name: "SwiftMath", targets: ["SwiftMath"])],
    targets: [
        .target(name: "SwiftMath", resources: [.copy("mathFonts.bundle")])
    ]
)
