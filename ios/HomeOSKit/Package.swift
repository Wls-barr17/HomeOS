// swift-tools-version:5.10
import PackageDescription

// Core of HomeOS for iOS: models, SQLite schema v2 (shared with Android), Store and all services/automations.
// No UI and no Firebase here, so `swift test` runs fast on any Mac.
let package = Package(
    name: "HomeOSKit",
    defaultLocalization: "en",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "HomeOSKit", targets: ["HomeOSKit"])],
    targets: [
        .target(name: "HomeOSKit", linkerSettings: [.linkedLibrary("sqlite3")]),
        .testTarget(name: "HomeOSKitTests", dependencies: ["HomeOSKit"]),
    ],
    swiftLanguageVersions: [.v5]
)
