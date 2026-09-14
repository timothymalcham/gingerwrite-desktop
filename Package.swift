// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Gingerwrite",
    platforms: [.macOS(.v15)],
    products: [.executable(name: "Gingerwrite", targets: ["Gingerwrite"])],
    targets: [
        .executableTarget(
            name: "Gingerwrite", resources: [.copy("Resources/Fonts")],
            linkerSettings: [.linkedLibrary("sqlite3")]),
        .testTarget(name: "GingerwriteTests", dependencies: ["Gingerwrite"]),
    ],
    swiftLanguageModes: [.v5]
)
