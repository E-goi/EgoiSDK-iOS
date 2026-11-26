// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "EgoiPushKit",
    platforms: [.iOS(.v17)],
    products: [
        // Add to the app target.
        .library(name: "EgoiPushKit", targets: ["EgoiPushKit"]),
        // Add to the Notification Service Extension target.
        .library(name: "EgoiPushKitExtension", targets: ["EgoiPushKitExtension"]),
    ],
    dependencies: [
        .package(url: "https://github.com/firebase/firebase-ios-sdk.git", from: "13.0.0"),
    ],
    targets: [
        // Shared code used by the app and the extension. Must stay app-extension-safe:
        // no UIKit, no UIApplication.
        .target(name: "EgoiPushCore"),
        .target(
            name: "EgoiPushKit",
            dependencies: [
                "EgoiPushCore",
                .product(name: "FirebaseMessaging", package: "firebase-ios-sdk"),
            ]
        ),
        .target(
            name: "EgoiPushKitExtension",
            dependencies: [
                "EgoiPushCore",
                .product(name: "FirebaseMessaging", package: "firebase-ios-sdk"),
            ]
        ),
        .testTarget(
            name: "EgoiPushCoreTests",
            dependencies: ["EgoiPushCore"],
            resources: [.copy("Fixtures")]
        ),
        .testTarget(
            name: "EgoiPushKitExtensionTests",
            dependencies: ["EgoiPushKitExtension", "EgoiPushCore"]
        ),
        .testTarget(
            name: "EgoiPushKitTests",
            dependencies: ["EgoiPushKit", "EgoiPushCore"]
        ),
    ],
    swiftLanguageModes: [.v6]
)
