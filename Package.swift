// swift-tools-version: 6.0
import PackageDescription

// The release workflow (.github/workflows/release.yml) writes this line: the xcframework it built and attached to the
// GitHub release, and its checksum. Before the first release it is nil, and the package uses a local build instead.
let release: (url: String, checksum: String)? = ("https://github.com/saitawngpha/TinyASRSwift/releases/download/0.1.0/CTinyASR.xcframework.zip", "efeb17b0ff56d1ada1f4cb941c49c674375a4aba7c911ebf6716c5cd6582eee3")

// TINYASR_LOCAL_BINARY=1 uses build/CTinyASR.xcframework from scripts/build-xcframework.sh (CI tests the new build so).
let useLocalBinary = release == nil || Context.environment["TINYASR_LOCAL_BINARY"] == "1"

let package = Package(
    name: "TinyASR",
    platforms: [.iOS(.v17), .macOS(.v13)],
    products: [
        .library(name: "TinyASR", targets: ["TinyASR"]),
    ],
    targets: [
        useLocalBinary
            ? .binaryTarget(name: "CTinyASR", path: "build/CTinyASR.xcframework")
            : .binaryTarget(name: "CTinyASR", url: release!.url, checksum: release!.checksum),
        .target(name: "TinyASR", dependencies: ["CTinyASR"]),
        .testTarget(name: "TinyASRTests", dependencies: ["TinyASR"]),
    ],
    swiftLanguageModes: [.v6]
)
