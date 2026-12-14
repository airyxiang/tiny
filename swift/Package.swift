// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "DevBox",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "DevBox", targets: ["DevBox"]),
    ],
    targets: [
        .systemLibrary(
            name: "CSQLite"
        ),
        .executableTarget(
            name: "DevBox",
            dependencies: ["CSQLite"],
            swiftSettings: [.swiftLanguageMode(.v5)],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("Carbon"),
                .linkedFramework("Security"),
                .linkedFramework("Vision"),
                .linkedFramework("Translation"),
            ]
        ),
        .testTarget(
            name: "DevBoxTests",
            dependencies: ["DevBox"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)
