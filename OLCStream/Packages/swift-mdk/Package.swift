// swift-tools-version: 5.7
import PackageDescription

// https://github.com/wang-bin/swift-mdk 0.40.1'in kaynağı (MIT). O paket MDK 0.40.1'e bağlı olduğu için
// burada durur, tek farkı daha yeni MDK'yi indirmesidir.
let package = Package(
    name: "swift-mdk",
    products: [.library(name: "swift-mdk", targets: ["swift-mdk"])],
    targets: [
        .binaryTarget(
            name: "mdk-sdk",
            url: "https://github.com/wang-bin/mdk-sdk/releases/download/v0.41.0/mdk-sdk-apple.zip",
            checksum: "ba4cb4718b660785c3c9bceb763baee9827e6431fabdfffc8f04be31f4131613"),
        .target(name: "swift-mdk", dependencies: ["mdk-sdk"]),
    ]
)
