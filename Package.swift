// swift-tools-version: 6.2
import PackageDescription
import Foundation

let nativeMathPrefix = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent(".native-math").path

// PencilKit stores drawing replica state in the main executable's preferences
// domain. Command-line products therefore need their own real Mach-O identity.
// version.py generates these plists from the sole Version.json source.
func nativeToolIdentity(_ name: String) -> [LinkerSetting] {
    let info = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .appendingPathComponent("Config/Generated-\(name)-Info.plist").path
    return [.unsafeFlags(["-Xlinker", "-sectcreate", "-Xlinker", "__TEXT",
        "-Xlinker", "__info_plist", "-Xlinker", info], .when(platforms: [.macOS]))]
}

#if os(Windows)
// The same native bridge is compiled under UCRT and exported as a small C ABI.
// Swift on Windows uses MSVC linkage. No C++ types cross the module boundary.
let nativeMathTarget: Target = .systemLibrary(name: "CNativeMath", path: "Sources/CNativeMath/include")
let nativeMathLinkage: [LinkerSetting] = [.linkedLibrary("AxiomNative")]
#else
let nativeMathTarget: Target = .target(name: "CNativeMath", publicHeadersPath: "include",
                cxxSettings: [.unsafeFlags(["-I" + nativeMathPrefix + "/include"])],
                linkerSettings: [.unsafeFlags(["-L" + nativeMathPrefix + "/lib", "-Xlinker", "-rpath", "-Xlinker", nativeMathPrefix + "/lib"]),
                                 .linkedLibrary("symengine"), .linkedLibrary("flint"), .linkedLibrary("mpfr"), .linkedLibrary("gmp")])
let nativeMathLinkage: [LinkerSetting] = []
#endif

let package = Package(
    name: "Axiom",
    platforms: [.macOS("27.0")],
    products: [
        .library(name: "AxiomMath", targets: ["AxiomMath"]),
        .library(name: "AxiomNumerics", targets: ["AxiomNumerics"]),
        .library(name: "AxiomPlot", targets: ["AxiomPlot"]),
        .library(name: "AxiomGeometry", targets: ["AxiomGeometry"]),
        .library(name: "AxiomDocument", targets: ["AxiomDocument"]),
        .library(name: "AxiomRecognition", targets: ["AxiomRecognition"]),
        .library(name: "AxiomAutomation", targets: ["AxiomAutomation"]),
        .library(name: "AxiomVersion", targets: ["AxiomVersion"]),
        .executable(name: "AxiomApp", targets: ["AxiomApp"]),
        .executable(name: "axiom", targets: ["AxiomCLI"]),
        .executable(name: "axiom-mcp", targets: ["AxiomMCP"])
    ],
    dependencies: [.package(path: "Vendor/SwiftMath")],
    targets: [
        nativeMathTarget,
        .target(name: "CWindowsCanvas", path: "Windows/Bridge/Canvas", publicHeadersPath: "include"),
        .target(name: "CWindowsRecognition", path: "Windows/Bridge/Recognition", publicHeadersPath: "include"),
        .target(name: "CWindowsFiles", path: "Windows/Bridge/FileSystem", publicHeadersPath: "include"),
        .target(name: "AxiomResources"),
        .target(name: "AxiomVersion", dependencies: ["AxiomResources"], resources: [.process("Resources")]),
        .target(name: "AxiomMath", dependencies: ["CNativeMath"], linkerSettings: nativeMathLinkage),
        .target(name: "AxiomNumerics", dependencies: ["AxiomMath"]),
        .target(name: "AxiomPlot"),
        .target(name: "AxiomGeometry", dependencies: ["AxiomMath", "AxiomNumerics"]),
        .target(name: "AxiomDocument", dependencies: ["AxiomResources", .target(name: "CWindowsFiles", condition: .when(platforms: [.windows]))], resources: [.process("Resources")]),
        .target(name: "AxiomRecognition", dependencies: ["AxiomMath", .target(name: "CWindowsRecognition", condition: .when(platforms: [.windows]))]),
        .target(name: "AxiomAutomation", dependencies: ["AxiomMath", "AxiomNumerics", "AxiomPlot", "AxiomGeometry", "AxiomDocument", "AxiomRecognition", "AxiomVersion", .target(name: "CWindowsCanvas", condition: .when(platforms: [.windows]))]),
        .executableTarget(name: "AxiomApp", dependencies: ["AxiomMath", "AxiomNumerics", "AxiomPlot", "AxiomGeometry", "AxiomDocument", "AxiomRecognition", "AxiomAutomation", "AxiomVersion", .product(name: "SwiftMath", package: "SwiftMath", condition: .when(platforms: [.macOS]))], exclude: ["AppIcon.icon"]),
        .executableTarget(name: "AxiomCLI", dependencies: ["AxiomAutomation", "AxiomVersion"], linkerSettings: nativeToolIdentity("CLI")),
        .executableTarget(name: "AxiomMCP", dependencies: ["AxiomAutomation", "AxiomVersion"], linkerSettings: nativeToolIdentity("MCP")),
        .testTarget(name: "AxiomMathTests", dependencies: ["AxiomMath"]),
        .testTarget(name: "AxiomNumericsTests", dependencies: ["AxiomNumerics"]),
        .testTarget(name: "AxiomPlotTests", dependencies: ["AxiomPlot"]),
        .testTarget(name: "AxiomGeometryTests", dependencies: ["AxiomGeometry"]),
        .testTarget(name: "AxiomDocumentTests", dependencies: ["AxiomDocument"]),
        .testTarget(name: "AxiomAutomationTests", dependencies: ["AxiomAutomation"]),
        .testTarget(name: "AxiomAppTests", dependencies: ["AxiomApp", "AxiomDocument", "AxiomAutomation", .product(name: "SwiftMath", package: "SwiftMath", condition: .when(platforms: [.macOS]))]),
        .testTarget(name: "AxiomRecognitionTests", dependencies: ["AxiomRecognition", "AxiomMath"]),
        .testTarget(name: "AxiomVersionTests", dependencies: ["AxiomVersion"])
    ],
    swiftLanguageModes: [.v6],
    cxxLanguageStandard: .cxx17
)

