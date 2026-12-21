// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MathTypeRevival",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "MathTypeRevival", targets: ["MathTypeRevival"]),
        .executable(name: "mtr", targets: ["mtr"]),
    ],
    targets: [
        .target(name: "MathCore"),
        .target(name: "MathLayout", dependencies: ["MathCore"]),
        .target(name: "MathExport", dependencies: ["MathCore", "MathLayout"]),
        .target(name: "EditorUI", dependencies: ["MathCore", "MathLayout", "MathExport"]),
        .target(name: "PagesBridge", dependencies: ["MathCore", "MathExport", "EditorUI"]),
        .executableTarget(name: "MathTypeRevival", dependencies: ["EditorUI", "PagesBridge"]),
        .executableTarget(name: "mtr", dependencies: ["MathCore", "MathLayout", "MathExport"]),
        .testTarget(name: "MathCoreTests", dependencies: ["MathCore"]),
        .testTarget(name: "MathLayoutTests", dependencies: ["MathLayout"]),
        // Golden PNGs are read by path (#filePath), not as bundle resources.
        .testTarget(name: "MathExportTests", dependencies: ["MathExport"], exclude: ["Golden"]),
        .testTarget(name: "EditorUITests", dependencies: ["EditorUI"]),
        // Seeded property and fuzz tests over the model, layout and export.
        .testTarget(name: "PropertyTests", dependencies: ["MathCore", "MathLayout", "MathExport"]),
        .testTarget(name: "PagesBridgeTests", dependencies: ["PagesBridge", "MathCore", "MathExport", "EditorUI"]),
        // Runs the built mtr binary; the dependency makes `swift test` build it first.
        .testTarget(name: "MtrTests", dependencies: ["mtr", "MathCore", "MathExport"]),
    ]
)
