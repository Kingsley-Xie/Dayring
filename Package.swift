// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Dayring",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "DayringCore", targets: ["DayringCore"]),
        .executable(name: "DayringApp", targets: ["DayringApp"]),
        .executable(name: "dayring", targets: ["dayring"])
    ],
    targets: [
        .target(
            name: "DayringCore",
            linkerSettings: [
                .linkedLibrary("sqlite3")
            ]
        ),
        .executableTarget(
            name: "DayringApp",
            dependencies: ["DayringCore"]
        ),
        .executableTarget(
            name: "dayring",
            dependencies: ["DayringCore"],
            path: "Sources/DayringCLI"
        ),
        .testTarget(
            name: "DayringCoreTests",
            dependencies: ["DayringCore"]
        )
    ],
    swiftLanguageModes: [.v5]
)
