// swift-tools-version: 5.10
import PackageDescription

let package = Package(
  name: "Remapster",
  platforms: [.macOS(.v14)],
  targets: [
    .executableTarget(name: "Remapster"),
    .testTarget(name: "RemapsterTests", dependencies: ["Remapster"]),
  ]
)
