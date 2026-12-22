#!/usr/bin/env bash
# Runs the tests with a working SDK. Extra arguments go to `swift test`.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
source scripts/sdk.sh
swift test "$@"
