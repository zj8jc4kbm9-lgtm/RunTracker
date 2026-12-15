// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "VentoRuntime",
    platforms: [.iOS(.v17)],
    products: [.library(name: "VentoRuntime", targets: ["VentoRuntime"])],
    targets: [
        .binaryTarget(name: "llama", url: "https://github.com/ggml-org/llama.cpp/releases/download/b13041/llama-b13041-xcframework.zip", checksum: "e5729e3c6df4115de85e98651bfe3c609e7343865439867f7dc0b5293698525b"),
        .target(name: "VentoRuntime", dependencies: ["llama"], publicHeadersPath: "include")
    ],
    cxxLanguageStandard: .cxx17
)
