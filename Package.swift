// swift-tools-version:5.9
// PathKit iOS SDK — deferred deep links, attribution, native share sheet.
// https://pathkit.dev

import PackageDescription

let package = Package(
    name: "PathKit",
    platforms: [
        .iOS(.v14),
        .macCatalyst(.v14)
    ],
    products: [
        .library(name: "PathKit", targets: ["PathKit"])
    ],
    targets: [
        .target(
            name: "PathKit",
            path: "Sources/PathKit",
            resources: [
                // Privacy Manifest — required by Apple for any third-party SDK
                // added to apps submitted after May 1, 2024.
                .copy("Resources/PrivacyInfo.xcprivacy")
            ]
        ),
        .testTarget(
            name: "PathKitTests",
            dependencies: ["PathKit"],
            path: "Tests/PathKitTests"
        )
    ]
)
