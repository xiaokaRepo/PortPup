// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "PortPup",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "PortPup", targets: ["PortPup"])
    ],
    targets: [
        .executableTarget(
            name: "PortPup",
            path: "Sources/PortPup",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("ServiceManagement")
            ]
        )
    ]
)
