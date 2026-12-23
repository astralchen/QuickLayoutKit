#!/bin/bash
# 专用模拟器使用独立账号和数据库。结果保留在新的临时目录中。
set -euo pipefail
cd "$(dirname "$0")/.."
id=${1:?请传入专用 iOS 模拟器 UDID}
mode=${2:-3}
out=$(mktemp -d "${TMPDIR:-/tmp}/chat-performance.XXXXXXXX")
echo "结果目录 $out"
destination="platform=iOS Simulator,id=$id"
if [[ "$mode" == build ]]; then destination="generic/platform=iOS Simulator"; fi
args=(-workspace "${QLK_PERFORMANCE_WORKSPACE:-QuickLayoutKit.xcworkspace}" -scheme Demo -configuration Release
    -destination "$destination" -disableAutomaticPackageResolution
    -parallel-testing-enabled NO -collect-test-diagnostics never -jobs 4 ENABLE_TESTABILITY=YES ONLY_ACTIVE_ARCH=YES)
if [[ -n "${QLK_PERFORMANCE_DERIVED_DATA:-}" ]]; then
    args+=(-derivedDataPath "$QLK_PERFORMANCE_DERIVED_DATA")
fi
# 限制 Release 测试包的编译范围，避免无关的 Debug 预览代码。应用仍使用完整的 Release 源码。
# ChatServiceTests 调用 ChatRecoveryTests 中的数据库完整性检查，编译时保留该扩展，执行范围仍由下方选择器决定。
excluded=()
while IFS= read -r path; do
    case "${path##*/}" in
        ChatScaleTests.swift|ChatScaleTests+Lifecycle.swift|ChatDatabaseTests.swift|ChatRecoveryTests.swift|ChatSearchIndexTests.swift|ChatServiceTests.swift|ChatTimelineTests.swift|ChatWindowTests.swift|ChatDeepPagingTests.swift|ChatTestAvailability.swift|ChatLaunchBenchmarkUITests.swift) ;;
        *) excluded+=("${path##*/}") ;;
    esac
done < <(find Demo/DemoTests Demo/DemoUITests -name '*.swift')
args+=("EXCLUDED_SOURCE_FILE_NAMES=${excluded[*]}")

run_test() {
    local name=$1 action=$2 log="$out/$1.log" rc=0
    shift 2
    echo "执行 $name"
    local invocation=("${args[@]}")
    # 可复用本脚本 build 产生的测试清单。此时只执行，不再解析工程或重新编译。
    if [[ -n "${QLK_PERFORMANCE_TESTRUN:-}" && "$mode" != build ]]; then
        invocation=(-xctestrun "$QLK_PERFORMANCE_TESTRUN" -destination "$destination"
                    -parallel-testing-enabled NO -collect-test-diagnostics never)
        action=test-without-building
    fi
    xcodebuild "${invocation[@]}" -destination-timeout 150 "$@" -resultBundlePath "$out/$name.xcresult" "$action" > "$log" 2>&1 || rc=$?
    grep -E 'H6 |H5 |百万行基准|P1-E |P3-J4 |Test run with|recorded an issue|: error:|TEST (EXECUTE )?(FAILED|SUCCEEDED)' "$log" || true
    if ((rc != 0)); then tail -12 "$log"; fi
    return "$rc"
}

if [[ "$mode" == build ]]; then
    run_test build build-for-testing "ARCHS=$(uname -m)"
    exit 0
fi
if [[ "$mode" == launch ]]; then
    export TEST_RUNNER_QLK_CHAT_LAUNCH_FIXTURE="$(uuidgen)"
    fixture='-only-testing:DemoTests/ChatScaleTests/launchFixture()'
    cleanup() {
        export TEST_RUNNER_QLK_CHAT_CLEANUP=1
        run_test cleanup test-without-building "$fixture" || exit 1
        grep -q '1 test in 1 suite passed' "$out/cleanup.log" || exit 1
    }
    trap cleanup EXIT
    run_test prepare test "$fixture"
    grep -q '1 test in 1 suite passed' "$out/prepare.log"
    run_test launch test-without-building -only-testing:DemoUITests/ChatLaunchBenchmarkUITests
    [[ $(grep -c 'P1-E 冷启动第' "$out/launch.log") -eq 3 ]]
    # 核对每一轮分段，避免同一轮重复打印掩盖其他轮次缺失。
    for round in 1 2 3; do
        [[ $(grep -c "P3-J4 启动第${round}轮毫秒" "$out/launch.log") -eq 1 ]]
    done
    exit 0
fi

# 直接选择完整的 Swift Testing 方法名，要求执行成功且实际产出本阶段数据。
method=""
unset TEST_RUNNER_QLK_CHAT_SOAK
case "$mode" in
    interaction) method=repeatedConversation; marker="H5 交互 P95" ;;
    resources) method=previewResources; marker="H5 预览 20 次" ;;
    soak) export TEST_RUNNER_QLK_CHAT_SOAK=1; method=accountEndurance; marker="H5 账号 40 轮" ;;
    endurance) method=accountEndurance; marker="H5 账号 40 轮" ;;
esac
if [[ -n "$method" ]]; then
    export TEST_RUNNER_QLK_CHAT_PERFORMANCE=1
    run_test "$mode" test "-only-testing:DemoTests/ChatScaleTests/$method()"
    grep -q '1 test in 1 suite passed' "$out/$mode.log"
    grep -q "$marker" "$out/$mode.log"
    if [[ "$mode" == soak ]]; then grep -q 'H5 完成账号轮数、持续模式 40 true' "$out/$mode.log"; fi
    exit 0
fi

export TEST_RUNNER_QLK_CHAT_SCALE=1
if [[ "$mode" == deep ]]; then
    run_test deep test -only-testing:DemoTests/ChatDeepPagingTests
    grep -q 'P1-E 深分页 5000 页' "$out/deep.log"
    exit 0
fi
[[ "$mode" =~ ^[1-9][0-9]*$ ]] || { echo "请指定正整数轮数、deep、launch、interaction、resources、endurance 或 soak" >&2; exit 2; }
suites=('-only-testing:DemoTests/ChatScaleTests/millionMessages()')
for suite in ChatDatabaseTests ChatSearchIndexTests ChatServiceTests ChatTimelineTests ChatWindowTests; do
    suites+=("-only-testing:DemoTests/$suite")
done
result=0
action=test
for ((n=1;n<=mode;n++)); do
    run_test "$n" "$action" "${suites[@]}" || result=1
    # 记录超预算轮次并继续。未执行基准时直接失败，避免下一轮误用旧构建。
    grep -q '百万行基准 20 次 P95' "$out/$n.log" || exit 1
    action=test-without-building
done
exit "$result"
