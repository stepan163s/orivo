// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Orivo",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "Orivo", targets: ["Orivo"])
    ],
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.5.2")
    ],
    targets: [
        // Header-only bindings to libmpv. Swift Build must not link a Cmpv.o.
        .systemLibrary(
            name: "Cmpv",
            path: "Sources/Cmpv"
        ),
        .testTarget(name: "OrivoTests", dependencies: ["Orivo"]),
        .executableTarget(
            name: "Orivo",
            dependencies: [
                "Cmpv",
                .product(name: "Sparkle", package: "Sparkle")
            ],
            path: "Sources/Orivo",
            resources: [
                .copy("Resources/Lampa")
            ],
            linkerSettings: [
                .unsafeFlags([
                    "-L/opt/homebrew/opt/mpv/lib",
                    "-L/usr/local/opt/mpv/lib",
                    "-L/Applications/IINA.app/Contents/Frameworks",
                    "-lmpv.2"
                ])
            ]
        )
    ]
)
