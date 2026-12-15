// swift-tools-version: 5.9

import PackageDescription

let package = Package(
  name: "clipforge",
  platforms: [
    .iOS("13.0"),
    .macOS("10.15"),
  ],
  products: [
    .library(name: "clipforge", targets: ["clipforge"])
  ],
  dependencies: [],
  targets: [
    .target(
      name: "clipforge",
      dependencies: [],
      resources: [
        .process("Resources")
      ]
    )
  ]
)
