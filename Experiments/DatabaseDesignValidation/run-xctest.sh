#!/bin/bash
set -euo pipefail

root="$(cd "$(dirname "$0")" && pwd)"
if [ "$#" -lt 2 ] || { [ "$1" != plain ] && [ "$1" != cipher ]; }; then
    echo "Usage: $0 {plain|cipher} <Xcode destination> [additional xcodebuild arguments]" >&2
    exit 2
fi

backend="$1"
destination="$2"
shift 2
python3 "$root/Tools/prepare.py" "$backend"
run="$root/.build/$backend"
results="$(mktemp -d "$run/results.XXXXXX")"
arguments=(
    test
    -project "$run/DatabaseDesignValidation.xcodeproj"
    -scheme DatabaseDesignValidation
    -destination "$destination"
    -derivedDataPath "$run/DerivedData"
    -resultBundlePath "$results/DatabaseDesignValidation.xcresult"
    -parallel-testing-enabled NO
)
if [ "$backend" = cipher ]; then
    arguments+=('SWIFT_ACTIVE_COMPILATION_CONDITIONS=$(inherited) SQLITE_HAS_CODEC')
fi

echo "XCTest result bundle: $results/DatabaseDesignValidation.xcresult"
exec xcodebuild "${arguments[@]}" "$@"
