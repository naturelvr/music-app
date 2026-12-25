// swift-tools-version: 6.0
// Only for the logic tests (`swift test`, CI job "Queue logic tests" on Ubuntu).
// The app itself is built from project.yml (XcodeGen); it compiles Sources/QueueLogic,
// Sources/PlaylistLogic, Sources/LyricsLogic, Sources/BrowseLogic, Sources/StreamLogic, Sources/ImportLogic, Sources/StatsLogic and
// Sources/AccountLogic as part of the app target, not as modules.
import PackageDescription

let package = Package(
    name: "QueueLogic",
    targets: [
        .target(name: "QueueLogic", path: "Sources/QueueLogic"),
        .testTarget(name: "QueueLogicTests", dependencies: ["QueueLogic"], path: "Tests/QueueLogicTests"),
        .target(name: "PlaylistLogic", path: "Sources/PlaylistLogic"),
        .testTarget(name: "PlaylistLogicTests", dependencies: ["PlaylistLogic"], path: "Tests/PlaylistLogicTests"),
        .target(name: "LyricsLogic", path: "Sources/LyricsLogic"),
        .testTarget(name: "LyricsLogicTests", dependencies: ["LyricsLogic"], path: "Tests/LyricsLogicTests"),
        .target(name: "BrowseLogic", path: "Sources/BrowseLogic"),
        .testTarget(name: "BrowseLogicTests", dependencies: ["BrowseLogic"], path: "Tests/BrowseLogicTests",
                    resources: [.copy("Fixtures")]),
        .target(name: "StreamLogic", path: "Sources/StreamLogic"),
        .testTarget(name: "StreamLogicTests", dependencies: ["StreamLogic"], path: "Tests/StreamLogicTests"),
        .target(name: "ImportLogic", path: "Sources/ImportLogic"),
        .testTarget(name: "ImportLogicTests", dependencies: ["ImportLogic"], path: "Tests/ImportLogicTests"),
        .target(name: "StatsLogic", path: "Sources/StatsLogic"),
        .testTarget(name: "StatsLogicTests", dependencies: ["StatsLogic"], path: "Tests/StatsLogicTests"),
        .target(name: "AccountLogic", path: "Sources/AccountLogic"),
        .testTarget(name: "AccountLogicTests", dependencies: ["AccountLogic"], path: "Tests/AccountLogicTests"),
        .target(name: "SyncLogic", path: "Sources/SyncLogic"),
        .testTarget(name: "SyncLogicTests", dependencies: ["SyncLogic"], path: "Tests/SyncLogicTests"),
    ]
)
