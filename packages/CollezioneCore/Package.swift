// swift-tools-version: 5.9
// Logic package for the Collezione app. Pure Swift (Foundation only):
// it must build and test on Linux with `swift test`.
import PackageDescription

let package = Package(
    name: "CollezioneCore",
    platforms: [
        .iOS(.v17),
        .macOS(.v14)
    ],
    products: [
        .library(name: "CollezioneCore", targets: ["CollezioneCore"])
    ],
    targets: [
        .target(name: "CollezioneCore", path: "Sources/CollezioneCore"),
        .testTarget(name: "CollezioneCoreTests", dependencies: ["CollezioneCore"], path: "Tests/CollezioneCoreTests")
    ]
)
