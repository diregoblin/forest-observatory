#!/usr/bin/env bash
set -euo pipefail
project_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$project_root"
mkdir -p artifacts
./tools/build_hydro.sh > artifacts/native-build.log 2>&1
native/build/hydro_checks > artifacts/native-check.json
native/build/hydro_checks --benchmark > artifacts/native-benchmark.json
native/build/fungi_checks > artifacts/fungi-native-check.json
native/build/soil_checks > artifacts/soil-native-check.json
native/build/restoration_checks > artifacts/restoration-native-check.json
./tools/run.sh --headless --editor --import --quit > artifacts/import.log 2>&1
exec python3 tools/check_suite.py
