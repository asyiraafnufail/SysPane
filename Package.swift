// swift-tools-version: 5.7
import PackageDescription

let package = Package(
    name: "SysPane",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .library(name: "SysPaneCore", targets: ["SysPaneCore"]),
        .executable(name: "SysPane", targets: ["SysPane"]),
        .executable(name: "CoreSelfCheck", targets: ["CoreSelfCheck"])
    ],
    dependencies: [],
    targets: [
        .target(
            name: "CSmartBridge",
            path: "Sources/CSmartBridge",
            publicHeadersPath: "include",
            linkerSettings: [
                .linkedFramework("IOKit"),
                .linkedFramework("CoreFoundation")
            ]
        ),
        .target(
            name: "SysPaneCore",
            dependencies: ["CSmartBridge"],
            path: "Sources/Core",
            linkerSettings: [
                .linkedFramework("IOKit"),
                .linkedFramework("CoreFoundation"),
                .linkedFramework("AppKit")
            ]
        ),
        .executableTarget(
            name: "SysPane",
            dependencies: ["SysPaneCore"],
            path: "Sources/App"
        ),
        .executableTarget(
            name: "CoreSelfCheck",
            dependencies: ["SysPaneCore"],
            path: "Sources/CoreSelfCheck"
        ),
        .testTarget(
            name: "AppCoreTests",
            dependencies: ["SysPaneCore"],
            path: "Tests/AppCoreTests"
        )
    ]
)
