// swift-tools-version: 6.2
import PackageDescription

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
    targets: [
        .target(name: "AxiomVersion", resources: [.process("Resources")]),
        .target(name: "AxiomMath"),
        .target(name: "AxiomNumerics"),
        .target(name: "AxiomPlot"),
        .target(name: "AxiomGeometry", dependencies: ["AxiomNumerics"]),
        .target(name: "AxiomDocument", resources: [.process("Resources")]),
        .target(name: "AxiomRecognition"),
        .target(name: "AxiomAutomation", dependencies: ["AxiomMath", "AxiomNumerics", "AxiomPlot", "AxiomGeometry", "AxiomDocument", "AxiomRecognition", "AxiomVersion"]),
        .executableTarget(name: "AxiomApp", dependencies: ["AxiomMath", "AxiomNumerics", "AxiomPlot", "AxiomGeometry", "AxiomDocument", "AxiomRecognition", "AxiomAutomation", "AxiomVersion"]),
        .executableTarget(name: "AxiomCLI", dependencies: ["AxiomAutomation", "AxiomVersion"]),
        .executableTarget(name: "AxiomMCP", dependencies: ["AxiomAutomation", "AxiomVersion"]),
        .testTarget(name: "AxiomMathTests", dependencies: ["AxiomMath"]),
        .testTarget(name: "AxiomNumericsTests", dependencies: ["AxiomNumerics"]),
        .testTarget(name: "AxiomPlotTests", dependencies: ["AxiomPlot"]),
        .testTarget(name: "AxiomGeometryTests", dependencies: ["AxiomGeometry"]),
        .testTarget(name: "AxiomDocumentTests", dependencies: ["AxiomDocument"]),
        .testTarget(name: "AxiomAutomationTests", dependencies: ["AxiomAutomation"]),
        .testTarget(name: "AxiomAppTests", dependencies: ["AxiomApp", "AxiomDocument", "AxiomAutomation"]),
        .testTarget(name: "AxiomRecognitionTests", dependencies: ["AxiomRecognition", "AxiomMath"]),
        .testTarget(name: "AxiomVersionTests", dependencies: ["AxiomVersion"])
    ],
    swiftLanguageModes: [.v6]
)

