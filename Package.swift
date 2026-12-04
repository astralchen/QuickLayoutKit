// swift-tools-version: 6.3
// swift-tools-version 声明构建此软件包所需的最低 Swift 版本。

import PackageDescription

let package = Package(
    name: "QuickLayoutKit",
    defaultLocalization: "en",
    platforms: [
        .iOS(.v15),
    ],
    products: [
        // 产品定义软件包生成并向其他软件包公开的可执行文件和库。
        .library(
            name: "QuickLayoutKit",
            targets: ["QuickLayoutKit"]
        ),
    ],
    dependencies: [
        .package(
            url: "https://github.com/facebookincubator/QuickLayout",
            branch: "main"
        ),
    ],
    targets: [
        // 目标是软件包的基本构成单元，用于定义模块或测试套件。
        // 目标可以依赖软件包中的其他目标以及依赖项提供的产品。
        .target(
            name: "QuickLayoutKit",
            dependencies: [
                "QuickLayout",
                "QuickLayoutKitCore",
                "QuickLayoutKitUIKit",
            ],
            path: "Sources/QuickLayoutKit/QuickLayoutKit"
        ),
        .target(
            name: "QuickLayoutKitCore",
            dependencies: [
                "QuickLayout",
            ],
            path: "Sources/QuickLayoutKit/QuickLayoutKitCore"
        ),
        .target(
            name: "QuickLayoutKitUIKit",
            dependencies: [
                "QuickLayout",
                "QuickLayoutKitCore",
            ],
            path: "Sources/QuickLayoutKit/QuickLayoutKitUIKit",
            resources: [.process("Resources")]
        ),
        .testTarget(
            name: "QuickLayoutKitTests",
            dependencies: ["QuickLayoutKit", "QuickLayoutKitCore", "QuickLayoutKitUIKit"]
        ),
    ]
)
