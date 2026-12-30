// swift-tools-version: 6.2
import PackageDescription

// 本地包只向宿主提供语义、客户端及本机模拟工厂。存储目标不单独交付。
let database = Target.Dependency.product(name: "GRDB", package: "GRDB.swift")
let package = Package(
    name: "ChatKit",
    platforms: [.iOS(.v15)],
    products: [
        .library(name: "ChatCore", targets: ["ChatCore"]),
        .library(name: "ChatRuntime", targets: ["ChatRuntime"]),
        .library(name: "ChatMock", targets: ["ChatMock"])
    ],
    dependencies: [
        .package(url: "https://github.com/groue/GRDB.swift.git", exact: "7.12.0")
    ],
    targets: [
        .target(name: "ChatCore"),
        .target(name: "ChatStorage", dependencies: ["ChatCore", database]),
        .target(name: "ChatRuntime", dependencies: ["ChatCore", "ChatStorage", database]),
        .target(name: "ChatMock", dependencies: ["ChatCore", database]),
        // 迁入的白盒测试直接声明内部模块与数据库依赖。媒体样本只进入测试资源包。
        .testTarget(
            name: "MigrationTests",
            dependencies: ["ChatCore", "ChatStorage", "ChatRuntime", "ChatMock", database],
            resources: [.copy("AttachmentPreviewResources.bundle")]
        ),
        .testTarget(name: "ChatRuntimeTests", dependencies: ["ChatCore", "ChatRuntime", "ChatStorage", "ChatMock", database])
    ],
    swiftLanguageModes: [.v6]
)
