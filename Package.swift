// swift-tools-version: 6.0
import PackageDescription

// EgoiSDK is a multi-module package: users add the package once and pick only the products they need.
// Each module lives in Sources/<Module> and Tests/<Module>. Push is the first one.
let package = Package(
    name: "EgoiSDK",
    platforms: [.iOS(.v17)],
    products: [
        // Push: add to the app target.
        .library(name: "EgoiPushKit", targets: ["EgoiPushKit"]),
        // Push: add to the Notification Service Extension target.
        .library(name: "EgoiPushKitExtension", targets: ["EgoiPushKitExtension"]),
    ],
    dependencies: [
        .package(url: "https://github.com/firebase/firebase-ios-sdk.git", from: "13.0.0"),
    ],
    targets: [
        // MARK: Push

        // Shared code used by the app and the extension. Must stay app-extension-safe:
        // no UIKit, no UIApplication.
        .target(name: "EgoiPushCore", path: "Sources/Push/Core"),
        .target(
            name: "EgoiPushKit",
            dependencies: [
                "EgoiPushCore",
                .product(name: "FirebaseMessaging", package: "firebase-ios-sdk"),
            ],
            path: "Sources/Push/Kit"
        ),
        .target(
            name: "EgoiPushKitExtension",
            dependencies: [
                "EgoiPushCore",
                .product(name: "FirebaseMessaging", package: "firebase-ios-sdk"),
            ],
            path: "Sources/Push/Extension"
        ),
        .testTarget(
            name: "EgoiPushCoreTests",
            dependencies: ["EgoiPushCore"],
            path: "Tests/Push/Core",
            resources: [.copy("Fixtures")]
        ),
        .testTarget(
            name: "EgoiPushKitExtensionTests",
            dependencies: ["EgoiPushKitExtension", "EgoiPushCore"],
            path: "Tests/Push/Extension"
        ),
        .testTarget(
            name: "EgoiPushKitTests",
            dependencies: ["EgoiPushKit", "EgoiPushCore"],
            path: "Tests/Push/Kit"
        ),
    ],
    swiftLanguageModes: [.v6]
)
