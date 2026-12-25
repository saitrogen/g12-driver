// swift-tools-version:5.9
import PackageDescription
let package = Package(
    name: "G12Driver", platforms: [.macOS(.v14)],
    targets: [
        .target(name: "G12Core"),
        .executableTarget(name: "G12Driver", dependencies: ["G12Core"]),
        .testTarget(name: "G12TutorialTests", dependencies: ["G12Driver", "G12Core"]),
        .testTarget(name: "G12PracticeTests", dependencies: ["G12Core"]),
        .testTarget(name: "G12InkTests", dependencies: ["G12Core"]),
        .testTarget(name: "G12BehaviorTests", dependencies: ["G12Core"]),
        .testTarget(name: "G12CoreTests", dependencies: ["G12Core"], resources: [.copy("Fixtures")]),
    ])
