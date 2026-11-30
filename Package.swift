// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Habit",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "Habit", path: "Sources/Habit")
    ]
)
