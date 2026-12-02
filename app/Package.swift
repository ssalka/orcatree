// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "Orcatree",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Orcatree", targets: ["Orcatree"]),
        .executable(name: "Snapshots", targets: ["Snapshots"]),
    ],
    targets: [
        // Talks to libexec/orcatree-bridge. Nothing a run does is decided in Swift.
        .target(name: "OrcatreeKit"),
        // The app's state and views.
        .target(name: "OrcatreeUI", dependencies: ["OrcatreeKit"]),
        .executableTarget(name: "Orcatree", dependencies: ["OrcatreeUI"]),
        // Draws each state of the window to a PNG without showing it.
        .executableTarget(name: "Snapshots", dependencies: ["OrcatreeUI"]),
        // Sets up the fake orca and claude from test/fakes, the way the bats tests do.
        .target(name: "TestSupport", dependencies: ["OrcatreeKit"], path: "Tests/TestSupport"),
        .testTarget(name: "OrcatreeKitTests", dependencies: ["OrcatreeKit", "TestSupport"]),
        .testTarget(name: "OrcatreeUITests", dependencies: ["OrcatreeUI", "TestSupport"]),
    ]
)
