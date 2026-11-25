// swift-tools-version: 6.2
//
// TrackrKit — everything the app needs that is not UI: the /api/v1 client,
// the response shapes, sign-in/session state and the per-workspace model.
// UI-free so it builds and tests without a simulator (`swift test` on macOS).

import PackageDescription

let package = Package(
    name: "TrackrKit",
    platforms: [.iOS(.v26), .macOS(.v26)],
    products: [
        .library(name: "TrackrKit", targets: ["TrackrKit"]),
    ],
    targets: [
        .target(name: "TrackrKit"),
        .testTarget(name: "TrackrKitTests", dependencies: ["TrackrKit"]),
    ]
)
