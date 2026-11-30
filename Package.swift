// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "tmt",
    platforms: [.macOS(.v14)],
    targets: [
        // libghostty, built from Ghostty's source by dev/build-engine.sh.
        .binaryTarget(name: "GhosttyKit", path: "Frameworks/GhosttyKit.xcframework"),
        .executableTarget(
            name: "tmt",
            dependencies: ["GhosttyKit"],
            path: "Sources/tmt",
            // What libghostty needs beyond what Swift links by itself: keyboard layouts and C++.
            linkerSettings: [.linkedFramework("Carbon"), .linkedLibrary("c++")]
        ),
        .testTarget(name: "tmtTests", dependencies: ["tmt"], path: "Tests/tmtTests"),
    ],
    swiftLanguageModes: [.v5]
)
