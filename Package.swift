// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Dayline",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "DaylineCore", targets: ["DaylineCore"]),
        .executable(name: "DaylineApp", targets: ["DaylineApp"]),
        .executable(name: "dayline", targets: ["dayline"])
    ],
    targets: [
        .target(
            name: "DaylineCore",
            linkerSettings: [
                .linkedLibrary("sqlite3")
            ]
        ),
        .executableTarget(
            name: "DaylineApp",
            dependencies: ["DaylineCore"]
        ),
        .executableTarget(
            name: "dayline",
            dependencies: ["DaylineCore"],
            path: "Sources/DaylineCLI"
        ),
        .testTarget(
            name: "DaylineCoreTests",
            dependencies: ["DaylineCore"]
        )
    ],
    swiftLanguageModes: [.v5]
)
