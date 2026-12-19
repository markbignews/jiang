// swift-tools-version: 5.10
import PackageDescription

let package = Package(
  name: "JiangCore", platforms: [.iOS("18.0"), .macOS(.v14)],
  products: [.library(name: "JiangCore", targets: ["JiangCore"])],
  targets: [
    .target(name: "JiangCore", resources: [.process("Art")]),
    .testTarget(
      name: "JiangCoreTests", dependencies: ["JiangCore"],
      resources: [.process("sample.hca"), .process("confetti.json")]),
  ])
