// swift-tools-version: 6.0
// Only for the queue-logic tests (`swift test`, CI job "Queue logic tests" on Ubuntu).
// The app itself is built from project.yml (XcodeGen); it compiles Sources/QueueLogic as part
// of the app target, not as a module.
import PackageDescription

let package = Package(
    name: "QueueLogic",
    targets: [
        .target(name: "QueueLogic", path: "Sources/QueueLogic"),
        .testTarget(name: "QueueLogicTests", dependencies: ["QueueLogic"], path: "Tests/QueueLogicTests"),
    ]
)
