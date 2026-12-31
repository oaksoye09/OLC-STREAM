// swift-tools-version: 6.1
import PackageDescription

/// AetherEngine kendi FFmpeg'iyle gelir. Uygulamadaki öteki FFmpeg'e bağlanmasın diye ayrı bir dinamik pakette durur.
let package = Package(
    name: "AetherKit",
    platforms: [.iOS("17.4")],
    products: [.library(name: "AetherKit", type: .dynamic, targets: ["AetherKit", "AetherCore"])],
    dependencies: [.package(url: "https://github.com/superuser404notfound/AetherEngine", exact: "7.87.0")],
    targets: [
        .target(name: "AetherKit"),
        .target(name: "AetherCore", dependencies: ["AetherKit", .product(name: "AetherEngine", package: "AetherEngine")]),
    ]
)
