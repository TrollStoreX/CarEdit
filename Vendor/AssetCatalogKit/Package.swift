// swift-tools-version:5.9
import PackageDescription
import Foundation

// Absolute paths, so the linker can find the CoreUI framework stub no matter where
// the package is checked out (SwiftPM evaluates this manifest on the build machine).
let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Sources")
let frameworksDir = sources.appendingPathComponent("CFrameworks").path

let package = Package(
    name: "AssetCatalogKit",
    platforms: [.iOS(.v15)],
    products: [
        .library(name: "AssetCatalogKit", targets: ["AssetCatalogKit"])
    ],
    targets: [
        .systemLibrary(name: "CFrameworks", path: "Sources/CFrameworks"),
        .target(
            name: "AssetCatalogKit",
            dependencies: ["CFrameworks"],
            linkerSettings: [
                // CoreUI is a private framework: link weakly so a device without it still
                // launches the app (features then report "unsupported" instead of crashing).
                .unsafeFlags(["-F", frameworksDir, "-weak_framework", "CoreUI"])
            ]
        )
    ]
)
