// swift-tools-version: 6.0
import Foundation
import PackageDescription

/// The link's TLS, built from MirrorTLS (Rust).
let tls = Context.packageDirectory + "/../build/tls"
if !FileManager.default.fileExists(atPath: tls + "/libmirror_tls.a") {
    fatalError("build/tls/libmirror_tls.a is missing. Run scripts/build-tls.sh first.")
}

// package-macos.sh sets it. The compiler then writes down the Shortcuts actions, which Xcode does by itself.
let constValues: [SwiftSetting] = Context.environment["MIRROR_CONST_VALUES"].map { folder in
    [.unsafeFlags(["-emit-const-values-path", "\(folder)/MirrorDesk.swiftconstvalues",
                   "-Xfrontend", "-const-gather-protocols-file", "-Xfrontend", "\(folder)/protocols.json"])]
} ?? []

let package = Package(
    name: "MirrorMac",
    defaultLocalization: "en",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        // The app in the Dock, the WidgetKit battery widget, and the menu bar app that stays for debugging.
        .executable(name: "MirrorDock", targets: ["MirrorDock"]),
        .executable(name: "MirrorWidget", targets: ["MirrorWidget"]),
        .executable(name: "MirrorApp", targets: ["MirrorAppLauncher"]),
        .library(name: "MirrorRenderer", targets: ["MirrorRenderer"]),
        .library(name: "MirrorDesk", targets: ["MirrorDesk"]),
        .executable(name: "mirror-desk", targets: ["MirrorDeskCLI"]),
        .executable(name: "mirror-window", targets: ["MirrorWindowCLI"]),
    ],
    // NearbyShare's dependencies. SwiftECC and BigInt are the versions NearDrop's Xcode project
    // resolves. SwiftProtobuf is newer: before 1.42.0 a crafted message was very slow to decode.
    dependencies: [
        .package(url: "https://github.com/apple/swift-protobuf.git", exact: "1.44.0"),
        .package(url: "https://github.com/leif-ibsen/SwiftECC", exact: "3.5.3"),
        .package(url: "https://github.com/leif-ibsen/BigInt", exact: "1.9.0"),
    ],
    targets: [
        // Every text that the user reads, in English and Urdu.
        .target(
            name: "MirrorWords",
            path: "Sources/MirrorWords",
            resources: [.process("Resources")]
        ),
        // The wire protocol between the Mac and the phone. See protocol/README.md.
        .target(
            name: "MirrorLink",
            dependencies: ["CMirrorTLS", "MirrorWords"],
            path: "Sources/MirrorLink"
        ),
        .target(
            name: "CMirrorTLS",
            path: "Sources/CMirrorTLS",
            linkerSettings: [.unsafeFlags(["-L\(tls)"]), .linkedLibrary("mirror_tls")]
        ),
        .target(
            name: "MirrorRenderer",
            dependencies: ["MirrorLink", "MirrorWords"],
            path: "Sources/MirrorRenderer"
        ),
        .target(
            name: "NearbyShare",
            dependencies: [
                .product(name: "SwiftProtobuf", package: "swift-protobuf"),
                .product(name: "SwiftECC", package: "SwiftECC"),
                .product(name: "BigInt", package: "BigInt"),
            ],
            path: "Vendor/NearbyShare",
            exclude: ["UNLICENSE", "README.md"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .target(
            name: "MirrorDesk",
            dependencies: ["MirrorLink", "MirrorRenderer", "MirrorWords", "NearbyShare"],
            path: "Sources/MirrorDesk",
            swiftSettings: constValues
        ),
        .executableTarget(
            name: "MirrorDeskCLI",
            dependencies: ["MirrorDesk", "MirrorLink"],
            path: "Sources/MirrorDeskCLI"
        ),
        .executableTarget(
            name: "MirrorWindowCLI",
            dependencies: ["MirrorDesk", "MirrorLink"],
            path: "Sources/MirrorWindowCLI"
        ),
        .executableTarget(
            name: "MirrorDock",
            dependencies: ["MirrorDesk"],
            path: "Sources/MirrorDock"
        ),
        .executableTarget(
            name: "MirrorWidget",
            path: "Sources/MirrorWidget",
            // macOS starts an extension there, not at main.
            linkerSettings: [.unsafeFlags(["-Xlinker", "-e", "-Xlinker", "_NSExtensionMain"])]
        ),
        .executableTarget(
            name: "MirrorAppLauncher",
            dependencies: [
                "MirrorDesk"
            ],
            path: "Sources/MirrorAppLauncher"
        ),
        .testTarget(
            name: "MirrorTests",
            dependencies: [
                "MirrorRenderer",
                "MirrorDesk",
                "MirrorLink",
                "MirrorDeskCLI",
                "MirrorWords",
                "NearbyShare"
            ],
            path: "Tests/MirrorTests"
        ),
    ]
)
