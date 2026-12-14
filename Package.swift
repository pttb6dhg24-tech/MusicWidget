// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "MusicWidget",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "MusicWidget", targets: ["MusicWidget"]),
        .library(name: "NowPlayingAdapter", type: .dynamic, targets: ["NowPlayingAdapter"]),
    ],
    targets: [
        .executableTarget(
            name: "MusicWidget",
            path: "Sources/MusicWidget"
        ),
        // Se carga dentro de /usr/bin/perl para obtener la miniatura de otras apps.
        .target(
            name: "NowPlayingAdapter",
            path: "Sources/NowPlayingAdapter"
        ),
    ]
)
