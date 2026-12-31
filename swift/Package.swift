// swift-tools-version: 5.10
import PackageDescription
let package = Package(
    name: "DockSwitcher",
    platforms: [.macOS(.v13)],
    products: [.executable(name: "DockSwitcher", targets: ["DockSwitcher"])],
    targets: [.target(name: "DockCore"), .executableTarget(name: "DockSwitcher", dependencies: ["DockCore"]), .executableTarget(name: "DockCoreChecks", dependencies: ["DockCore"], path: "Tests/DockCoreTests")]
)
