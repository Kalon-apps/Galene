#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM
#
# Runs the test suites on a Mac that has only the Command Line Tools, with the XCTest stand-in in Tests/XCTestStandIn.
#   Scripts/run-tests.sh [--list] [--jobs N] [Class or Class/testMethod ...]
#   Scripts/run-tests.sh --self-test     checks the stand-in itself
set -euo pipefail
cd "$(dirname "$0")/.."

build_path="${GALENE_BUILD_PATH:-$PWD/.build}"
export GALENE_XCTEST_STAND_IN=1

run() {
    local product="$1"
    shift
    swift build --scratch-path "$build_path" --product "$product" >&2
    "$build_path/debug/$product" "$@"
}

if [[ "${1:-}" != "--self-test" ]]; then
    # The tests of the shell completions call the command. This keeps them from using one that is installed.
    env -u GALENE_XCTEST_STAND_IN swift build --scratch-path "$build_path/command" --product galenectl >&2
    export PATH="$build_path/command/debug:$PATH"
    run galene-tests "$@"
    exit
fi

output="$(run stand-in-self-tests || true)"
expected="$("$build_path/debug/stand-in-self-tests" --list | grep '^StandInFailingTests/')"
reported="$(sed -n '/^Failing tests:/,$p' <<<"$output" | grep -o 'StandInFailingTests/[A-Za-z]*\|StandInPassingTests/[A-Za-z]*' | sort -u)"
if [[ "$reported" == "$expected" ]] && grep -q "^Ran 17 of 17 tests, 9 failed.$" <<<"$output"; then
    echo "The stand-in reports every deliberate failure and nothing else."
else
    echo "$output"
    exit 1
fi
