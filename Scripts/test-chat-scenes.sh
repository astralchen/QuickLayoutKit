#!/bin/bash
# 仅为本次 iPad 模拟器测试生成场景配置和独立应用标识，不修改 Demo 的源清单。
set -euo pipefail
cd "$(dirname "$0")/.."
id=${1:?请传入 iPad 模拟器 UDID}
shift
folder=$(mktemp -d "${TMPDIR:-/tmp}/chat-scenes.XXXXXXXX")
manifest="$folder/Info.plist"
trap 'rm -f "$manifest"; rmdir "$folder"' EXIT
plutil -replace UIApplicationSceneManifest.UIApplicationSupportsMultipleScenes -bool YES \
    -o "$manifest" Demo/Demo/Info.plist
export TEST_RUNNER_QLK_CHAT_REGRESSION_ACCOUNT="$(uuidgen)"
export TEST_RUNNER_QLK_CHAT_SCENES=1
xcodebuild -workspace QuickLayoutKit.xcworkspace -scheme Demo -configuration Debug \
    -destination "platform=iOS Simulator,id=$id" -parallel-testing-enabled NO -jobs 4 \
    -disableAutomaticPackageResolution -collect-test-diagnostics never \
    "QLK_DEMO_INFO_PLIST=$manifest" QLK_SCENE_TEST_SUFFIX=.ChatScenes \
    -only-testing:DemoTests/ChatSceneTests "$@" test
