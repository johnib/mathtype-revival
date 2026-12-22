// swift-tools-version: 6.0
// SPDX-License-Identifier: LicenseRef-MITNC-1.0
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
        // The app's log (#309): Foundation and os only. mtr does not use it.
        .target(name: "Diagnostics"),
        .target(name: "EditorUI", dependencies: ["MathCore", "MathLayout", "MathExport", "Diagnostics"]),
        .target(name: "PagesBridge", dependencies: ["MathCore", "MathExport", "EditorUI", "Diagnostics"]),
        // Telemetry for the app only (#314): the send gate, IDs and build identity. mtr does not use it.
        .target(name: "Telemetry", dependencies: ["Diagnostics"]),
        .executableTarget(name: "MathTypeRevival", dependencies: ["EditorUI", "PagesBridge", "Diagnostics", "Telemetry"]),
        .executableTarget(name: "mtr", dependencies: ["MathCore", "MathLayout", "MathExport"]),
        .testTarget(name: "MathCoreTests", dependencies: ["MathCore"]),
        .testTarget(name: "MathLayoutTests", dependencies: ["MathLayout"]),
        // Golden PNGs are read by path (#filePath), not as bundle resources.
        .testTarget(name: "MathExportTests", dependencies: ["MathExport"], exclude: ["Golden"]),
        .testTarget(name: "EditorUITests", dependencies: ["EditorUI", "Diagnostics"]),
        // Seeded property and fuzz tests over the model, layout and export.
        .testTarget(name: "PropertyTests", dependencies: ["MathCore", "MathLayout", "MathExport"]),
        // The OTLP bodies' golden files are read by path (#filePath).
        .testTarget(name: "TelemetryTests", dependencies: ["Telemetry", "Diagnostics", "PagesBridge"], exclude: ["Fixtures"]),
        // Also the app delegate: it is what joins the editor and Pages.
        .testTarget(name: "PagesBridgeTests",
                    dependencies: ["MathTypeRevival", "PagesBridge", "MathCore", "MathExport", "EditorUI", "Diagnostics"]),
        // Runs the built mtr binary; the dependency makes `swift test` build it first.
        .testTarget(name: "MtrTests", dependencies: ["mtr", "MathCore", "MathExport"]),
    ]
)
