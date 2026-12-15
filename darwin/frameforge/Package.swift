// swift-tools-version: 5.9

import PackageDescription

let package = Package(
  name: "frameforge",
  platforms: [
    .iOS("13.0"),
    .macOS("10.15"),
  ],
  products: [
    .library(name: "frameforge", targets: ["frameforge"])
  ],
  dependencies: [],
  targets: [
    .target(
      name: "frameforge",
      dependencies: [],
      resources: [
        .process("Resources")
      ]
    )
  ]
)
