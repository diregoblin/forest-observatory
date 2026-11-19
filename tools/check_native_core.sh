#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
build=artifacts/pre-commit-native
cmake -S native -B "$build" -DFOREST_EXTENSION=OFF -DCMAKE_BUILD_TYPE=Release
cmake --build "$build" --parallel 4
ctest --test-dir "$build" --output-on-failure
