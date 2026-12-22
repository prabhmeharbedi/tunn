// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Tunn",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "Tunn", targets: ["Tunn"])
    ],
    dependencies: [.package(url: "https://github.com/jpsim/Yams.git", from: "6.0.0")],
    targets: [
        .executableTarget(
            name: "Tunn",
            dependencies: ["Yams"],
            path: "Sources/Tunn",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("CoreAudio"),
                .linkedFramework("AudioToolbox"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("Accelerate"),
                .linkedFramework("Carbon"),
                .linkedFramework("IOKit"),
                .linkedFramework("CoreImage"),
                .linkedFramework("Metal"),
                .linkedFramework("MetalKit"),
                .linkedFramework("ServiceManagement")
            ]
        ),
        .testTarget(name: "TunnTests", dependencies: ["Tunn"])
    ]
)
