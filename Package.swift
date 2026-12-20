// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "SiriMoteAmp",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "SiriMoteAmp",
            path: "Sources/SiriMoteAmp",
            linkerSettings: [
                .linkedFramework("IOKit"),
                .linkedFramework("AppKit"),
                .linkedFramework("CoreAudio"),
            ]
        )
    ]
)
