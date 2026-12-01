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
python - <<'PY'
from pathlib import Path
for name in ('native-plant-physiology-check.json', 'native-animal-queries-check.json', 'dense-bins-check.json', 'fungi-maps/report.json', 'fungi-maps/headless-report.json', 'spring-check.json', 'water-chunks-check.json', 'timeline-debt-check.json', 'animal-fastpath-check.json', 'native-plant-light-check.json', 'herb-geometry-check.json', 'fauna-geometry-check.json', 'bird-flight-check.json', 'terrain-upgrade-check.json', 'wind-check.json', 'spatial-rain-check.json', 'fronts-check.json'):
    Path('artifacts', name).unlink(missing_ok=True)
for name in ('alarm-trails-check.json', 'water-check.json', 'contracts.json', 'controls.json', 'ecology-check.json', 'fungi-check.json', 'understory-check.json', 'animals-check.json', 'population-check.json', 'animal-behaviour-check.json', 'fungus-pick-check.json', 'observation-check.json', 'world-check.json', 'ecosystem-check.json', 'worker-check.json', 'weather-habitat-check.json', 'initial-deadwood-check.json', 'animal-motion-check.json', 'food-web-check.json', 'place-memory-check.json', 'soil-layers-check.json', 'soil-layers-controls.json', 'boars-check.json', 'detail-distance-check.json', 'site-surface-check.json', 'wild-understory-check.json'):
    Path('artifacts', name).unlink(missing_ok=True)
PY
for name in hydro fauna wood; do
  rm -f "artifacts/beaver-${name}-check.json"
  timeout 60 ./tools/run.sh --headless --script "res://tools/check_beaver_${name}.gd" > "artifacts/beaver-${name}-check.log" 2>&1
  python - "$name" <<'CHECK'
import json, sys
from pathlib import Path
stem = Path(f"artifacts/beaver-{sys.argv[1]}-check")
assert json.loads(stem.with_suffix(".json").read_text())["passed"] is True
assert "ERROR:" not in stem.with_suffix(".log").read_text()
CHECK
done
timeout 100 ./tools/run.sh --headless --script res://tools/check_beaver_world.gd -- --floodplain > artifacts/beaver-world-regression.log 2>&1
grep -q '"passed": true' artifacts/beaver-world-floodplain-check.json
! grep -q 'ERROR:' artifacts/beaver-world-regression.log || exit 1
timeout 60 ./tools/run.sh --headless --script res://tools/check_floodplain_entry.gd > artifacts/beaver-entry.log 2>&1
grep -q 'FLOODPLAIN_ENTRY passed' artifacts/beaver-entry.log
timeout 45 ./tools/run.sh --headless --script res://tools/check_spring.gd > artifacts/spring-check.log 2>&1
timeout 90 ./tools/run.sh --headless --script res://tools/check_water.gd > artifacts/water-check.log 2>&1
timeout 30 ./tools/run.sh --headless --script res://tools/check_water_chunks.gd > artifacts/water-chunks-check.log 2>&1
timeout 45 ./tools/run.sh --headless --script res://tools/check_native_plant_light.gd > artifacts/native-plant-light-check.log 2>&1
timeout 45 ./tools/run.sh --headless --script res://tools/check_native_plant_physiology.gd > artifacts/native-plant-physiology-check.log 2>&1
timeout 45 ./tools/run.sh --headless --script res://tools/check_native_animal_queries.gd > artifacts/native-animal-queries-check.log 2>&1
timeout 90 ./tools/run.sh --headless --script res://tools/check_timeline_debt.gd > artifacts/timeline-debt-check.log 2>&1
timeout 30 ./tools/run.sh --headless --script res://tools/check_contracts.gd > artifacts/contracts.log 2>&1
timeout 30 ./tools/run.sh --headless --script res://tools/check_terrain_upgrade.gd > artifacts/terrain-upgrade-check.log 2>&1
timeout 30 ./tools/run.sh --headless --script res://tools/check_canopy.gd > artifacts/canopy-check.log 2>&1
timeout 30 ./tools/run.sh --headless --script res://tools/check_herb_geometry.gd > artifacts/herb-geometry-check.log 2>&1
timeout 30 ./tools/run.sh --headless --script res://tools/check_plant_lod.gd > artifacts/plant-lod-check.log 2>&1
timeout 60 ./tools/run.sh --headless --script res://tools/check_fronts.gd > artifacts/fronts-check.log 2>&1
timeout 45 ./tools/run.sh --headless --script res://tools/check_spatial_rain.gd > artifacts/spatial-rain-check.log 2>&1
timeout 45 ./tools/run.sh --headless --script res://tools/check_wind.gd > artifacts/wind-check.log 2>&1
timeout 90 ./tools/run.sh --headless --script res://tools/check_ecology.gd > artifacts/ecology-check.log 2>&1
timeout 90 ./tools/run.sh --headless --script res://tools/check_fungi.gd > artifacts/fungi-check.log 2>&1
timeout 90 ./tools/run.sh --headless --script res://tools/check_understory.gd > artifacts/understory-check.log 2>&1
timeout 45 ./tools/run.sh --headless --script res://tools/check_ecosystem.gd > artifacts/ecosystem-check.log 2>&1
timeout 25 ./tools/run.sh --headless --script res://tools/check_bird_flight.gd > artifacts/bird-flight-check.log 2>&1
timeout 40 ./tools/run.sh --headless --script res://tools/check_fauna_geometry.gd > artifacts/fauna-geometry-check.log 2>&1
timeout 40 ./tools/run.sh --headless --script res://tools/check_alarm_trails.gd > artifacts/alarm-trails-check.log 2>&1
timeout 45 ./tools/run.sh --headless --script res://tools/check_animals.gd > artifacts/animals-check.log 2>&1
timeout 45 ./tools/run.sh --headless --script res://tools/check_animal_fastpath.gd > artifacts/animal-fastpath-check.log 2>&1
timeout 45 ./tools/run.sh --headless --script res://tools/check_dense_bins.gd > artifacts/dense-bins-check.log 2>&1
timeout 45 ./tools/run.sh --headless --script res://tools/check_animal_spawn.gd > artifacts/animal-spawn-check.log 2>&1
timeout 45 ./tools/run.sh --headless --script res://tools/check_population.gd > artifacts/population-check.log 2>&1
timeout 45 ./tools/run.sh --headless --script res://tools/check_animal_behaviour.gd > artifacts/animal-behaviour-check.log 2>&1
timeout 45 ./tools/run.sh --headless --script res://tools/check_weather_habitat.gd > artifacts/weather-habitat-check.log 2>&1
timeout 60 ./tools/run.sh --headless --script res://tools/check_wild_understory.gd > artifacts/wild-understory-check.log 2>&1
timeout 45 ./tools/run.sh --headless --script res://tools/check_initial_deadwood.gd > artifacts/initial-deadwood-check.log 2>&1
timeout 45 ./tools/run.sh --headless --script res://tools/check_place_memory.gd > artifacts/place-memory-check.log 2>&1
timeout 30 ./tools/run.sh --headless --script res://tools/check_soil_layers.gd > artifacts/soil-layers-check.log 2>&1
timeout 90 ./tools/run.sh --headless --script res://tools/check_fungi_maps.gd -- --check-fungi-maps > artifacts/fungi-maps-check.log 2>&1
timeout 45 ./tools/run.sh --headless -- --check-soil-layers > artifacts/soil-layers-controls.log 2>&1
timeout 30 ./tools/run.sh --headless --script res://tools/check_detail_distance.gd > artifacts/detail-distance-check.log 2>&1
timeout 45 ./tools/run.sh --headless --script res://tools/check_site_surface.gd > artifacts/site-surface-check.log 2>&1
timeout 45 ./tools/run.sh --headless --script res://tools/check_smooth_motion.gd > artifacts/smooth-motion-headless.log 2>&1
timeout 20 ./tools/run.sh --headless --script res://tools/check_animal_motion.gd > artifacts/animal-motion-check.log 2>&1
timeout 25 ./tools/run.sh --headless --script res://tools/check_short_animal_motion.gd > artifacts/short-animal-motion-check.log 2>&1
timeout 45 ./tools/run.sh --headless --script res://tools/check_fungus_pick.gd > artifacts/fungus-pick-check.log 2>&1
timeout 30 ./tools/run.sh --headless --script res://tools/check_observation.gd > artifacts/observation-check.log 2>&1
timeout 45 ./tools/run.sh --headless -- --check-worker > artifacts/worker-check.log 2>&1
timeout 90 ./tools/run.sh --headless -- --check-boars > artifacts/boars-check.log 2>&1
timeout 90 ./tools/run.sh --headless -- --check-food-web > artifacts/food-web-check.log 2>&1
timeout 180 ./tools/run.sh --headless -- --check-world > artifacts/world-check.log 2>&1
timeout 90 ./tools/run.sh --headless -- --check-controls > artifacts/smoke.log 2>&1
rm -f artifacts/beaver-valley-bed-check.json
timeout 120 ./tools/run.sh --headless --script res://tools/check_restoration.gd -- --valley --beaver-bed > artifacts/beaver-valley-bed-check.log 2>&1
timeout 180 ./tools/run.sh --headless --script res://tools/check_restoration.gd > artifacts/restoration-check.log 2>&1
python - <<'PY'
import json
from pathlib import Path
root = Path('artifacts')
for name in ('native-animal-queries-check', 'native-plant-physiology-check', 'canopy-check', 'plant-lod-check', 'dense-bins-check', 'animal-spawn-check', 'short-animal-motion-check', 'water-chunks-check', 'timeline-debt-check', 'animal-fastpath-check', 'native-plant-light-check', 'herb-geometry-check', 'fauna-geometry-check', 'bird-flight-check', 'terrain-upgrade-check', 'wind-check', 'spatial-rain-check', 'fronts-check'):
    assert json.loads((root / (name + '.json')).read_text()).get('passed') is True
    assert 'ERROR:' not in (root / (name + '.log')).read_text()
for name in ('native-plant-physiology-check', 'native-check', 'water-check', 'contracts', 'ecology-check', 'fungi-native-check', 'fungi-check', 'soil-native-check', 'understory-check', 'animals-check', 'observation-check', 'world-check', 'controls', 'ecosystem-check', 'worker-check'):
    result = json.loads((root / (name + '.json')).read_text())
    assert result.get('passed') is True, (name, result)
for name in ('alarm-trails-check', 'spring-check', 'population-check', 'animal-behaviour-check', 'fungus-pick-check', 'weather-habitat-check', 'animal-motion-check', 'food-web-check', 'place-memory-check', 'soil-layers-check', 'soil-layers-controls', 'boars-check', 'detail-distance-check', 'site-surface-check', 'wild-understory-check'):
    result = json.loads((root / (name + '.json')).read_text())
    assert result.get('passed') is True, (name, result)
    assert 'ERROR:' not in (root / (name + '.log')).read_text()
for name in ('water-check.log', 'contracts.log', 'ecology-check.log', 'fungi-check.log', 'understory-check.log', 'animals-check.log', 'observation-check.log', 'world-check.log', 'smoke.log', 'ecosystem-check.log', 'worker-check.log'):
    log = (root / name).read_text()
    assert 'ERROR:' not in log, (name, log[-4000:])
assert 'ERROR:' not in (root / 'beaver-valley-bed-check.log').read_text()
for name in ('restoration-native-check', 'restoration-wasteland-check', 'beaver-valley-bed-check'):
    assert json.loads((root / (name + '.json')).read_text()).get('passed') is True
assert 'ERROR:' not in (root / 'restoration-check.log').read_text()
editor_log = (root / 'import.log').read_text()
assert json.loads((root / 'fungi-maps/headless-report.json').read_text()).get('passed') is True
assert 'FUNGI_MAPS ' in (root / 'fungi-maps-check.log').read_text()
assert 'ERROR:' not in (root / 'fungi-maps-check.log').read_text()
assert json.loads((root / 'initial-deadwood-check.json').read_text()).get('passed') is True
assert 'ERROR:' not in (root / 'initial-deadwood-check.log').read_text()
assert 'SCRIPT ERROR' not in editor_log and 'Failed to load' not in editor_log
assert json.loads((root / 'smooth-motion/headless-report.json').read_text()).get('passed') is True
assert 'ERROR:' not in (root / 'smooth-motion-headless.log').read_text()
print('PASS: hydrology, shared soil, plant/fungi/animal models, observer, whole-world save and controls')
PY
