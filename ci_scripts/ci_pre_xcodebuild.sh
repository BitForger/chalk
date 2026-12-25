#!/bin/sh
# Xcode Cloud runs this before each xcodebuild action.
# The cycle privacy tests read the sources, which are only here while building, not on the machine that runs the tests.
set -e

[ "$CI_XCODEBUILD_ACTION" = "build-for-testing" ] || exit 0

cd "$(dirname "$0")/../Packages/ChalkCore"
swift test --filter CycleIsolationTests --scratch-path "${TMPDIR:-/tmp}/chalk-core-tests"
