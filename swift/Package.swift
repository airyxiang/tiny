// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "DevBox",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "Tiny", targets: ["DevBox"]),
    ],
    dependencies: [
        .package(url: "https://github.com/sqlcipher/SQLCipher.swift.git", exact: "4.22.0"),
    ],
    targets: [
        .executableTarget(
            name: "DevBox",
            dependencies: [.product(name: "SQLCipher", package: "SQLCipher.swift")],
            swiftSettings: [.swiftLanguageMode(.v5), .unsafeFlags(["-Xcc", "-DSQLITE_HAS_CODEC=1"])],
            linkerSettings: [
                .unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks",
                              "-Xlinker", "-rpath", "-Xlinker", "@loader_path"]),
                .linkedFramework("AppKit"),
                .linkedFramework("Carbon"),
                .linkedFramework("Security"),
                .linkedFramework("Vision"),
                .linkedFramework("Translation"),
            ]
        ),
        .testTarget(
            name: "DevBoxTests",
            dependencies: ["DevBox", .product(name: "SQLCipher", package: "SQLCipher.swift")],
            swiftSettings: [.swiftLanguageMode(.v5), .unsafeFlags(["-Xcc", "-DSQLITE_HAS_CODEC=1"])]
        ),
    ]
)
