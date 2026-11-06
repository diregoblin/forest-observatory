# Native animal queries and movement geometry

6 November 2026. Baseline: `754ea47` (native plant physiology and live
home-cover witnesses). Linux x86_64, Redot 26.3, i5-10600KF, 32 GB RAM,
RTX 3070 Ti. The timed workload is the default seeded world and its headless
CPU coupled tick. These measurements describe simulation latency.

## Experiment and execution boundary

The plant pass left animal decisions as the largest phase. The next profile
identified repeated local-weather construction, ordered plant-neighbour scans,
food/cover eligibility checks and movement probes. Inclusive profile entries
overlap: `_edible` includes `_food_carbon`, and `_move` includes trail probes.
Adding those entries would overestimate their removable cost.

The experiment in `artifacts/native-animal/PLAN.md` requires exact complete
model/RNG trajectories and a full-tick gain exceeding duplicate-reference drift.
Any changed trajectory or absent end-to-end gain rejects the implementation.
The existing extension provides the native execution path.

`ForestAnimalQueriesNative` implements four operations:

- Rebuild the derived plant spatial index with stable IDs and ascending
  candidate order within row-major bins. A failed rebuild preserves the old
  index. Each query reads current positions for its distance filter.
- Select a food/cover target from live plant status, biomass, fruit, size,
  memories and water depth. Food depletion and death remain visible during the
  same animal step. Ties and the `decision_checks` counter retain their order.
- Calculate trail preference and movement candidates, including home/world
  boundaries, flooded midpoints, swimming, slope and escape alternatives.
  Terrain height is sampled through the original read-only callback in candidate
  order. The common GDScript commit performs movement accounting, orientation,
  carbon debit and respiration.
- The existing `ForestWeatherFieldNative` supplies just local wind magnitude and
  rain fraction for shelter decisions, reusing its immutable cloud field. The
  public uniform-forcing path remains available when frontal forcing is absent.

Animal decisions and resource transactions retain their sequential order.
Physiology, hunting, reproduction, memories, alarms and the C/N/P owners keep
their existing implementations. This pass moves expensive query loops across
the interpreter boundary; it introduces no parallel animal updates or food cache.

Species traits are rebuilt from resources each step. Public target calls outside
a step refresh them immediately. `animals.use_native_queries = false` selects the
GDScript reference and rebuilds the derived index when switched. Both paths
retain `_bin_width`, which the separate insect index also consumes.

Geometry uses the engine's float32 vectors with the original scalar/vector cast
boundaries. Scalar arithmetic and authoritative C/N/P remain float64. The build
retains `-ffp-contract=off`. Exact parity below applies to the checked build and
platform.

## Paired full-tick measurement

Four modes rotate order with alternate reversal. Each restores the same complete
world and executes the real coupled tick. Every round compares all model
snapshots and RNG across modes. Four warm-up rounds are discarded; twelve paired
rounds remain. The null mode duplicates the baseline. No other benchmark runs
concurrently.

Median elapsed times, milliseconds:

| Mode | Full tick | Animals |
|---|---:|---:|
| Original execution: GDScript plants, full cover searches | 407.064 | 182.744 |
| Baseline `754ea47`: native plants and home witnesses | 289.598 | 168.724 |
| Native animal queries and movement | 222.508 | 100.726 |
| Duplicate baseline, null control | 292.812 | 170.232 |

The animal pass reduces whole-tick median time by **23.2%**, or **1.302×**
throughput. The animal phase falls **40.3%**, or **1.675×**. Median paired
whole-tick saving is 68.713 ms, with observed paired savings 45.908–81.257 ms.
The null paired saving has median −0.606 ms and range −19.444 to +16.710 ms.
Native full ticks range from 206.346 to 241.602 ms.

Combined with the preceding plant/witness pass, the same-run original mode gives
**407.064 → 222.508 ms**, **45.3% less time**, **1.829×** throughput. Absolute
times varied between runs: the plant report's earlier 351 → 250 ms measurement
belongs to its own paired run. The combined figure here uses the four modes
measured together. Full-tick tenfold acceleration remains unachieved.

## Verification

- Weather: **1,215** exact wind/rain comparisons over five times, three forced
  weather settings and a 9×9 position grid. Shelter thresholds are checked just
  below, exactly at and just above each result. Uniform forcing is a separate
  control.
- Spatial index: **26** ordered reference comparisons, including dead entries,
  edges, zero/large radii, live position changes and appended IDs; invalid rebuild
  atomicity is checked separately.
- Target selection: **13** live-state cases, covering depleted food, death,
  memory expiry, food-memory preference, wet candidates, fruit/vegetation
  fallback, cover threshold and tie order. Malformed shapes are rejected.
- Movement: **10** exact geometry comparisons: off-trail, worn trail, escape,
  blocked water, swimming, flying, slope, home boundary, world edge and absent
  habitat. Blocked-water and swimming controls assert their intended outcomes.
- Pre-edit golden trajectories from the plant experiment: six ordinary-weather
  ticks and six forced-rain ticks replayed through both animal implementations:
  **24 complete model/RNG, light, cover-column and budget comparisons**, all exact.
  That golden was captured before native physiology; it was never regenerated
  from the optimized implementation.
- Every timed round compares complete model states and RNG across all four modes.
- Final `./tools/check.sh`: **PASS**, all **47 guarded engine scenarios** and
  **three native suites**. Every scenario log has a successful guard exit and no
  `ERROR:`. The whole-world check includes 33 coupled ticks for its budget assay,
  exact saved continuation and a deliberately injected nitrogen error that the
  auditor detects.

The old `Water` and `FloodedExit` test adapters have been removed. Feeding,
starvation, sleep and flooded-escape checks use a real `ForestWatershed`.
Scenario depth changes restore the native owner's snapshot and adjust initial
water storage by the same volume. Controlled food/soil pools retain independent
ledger checks. Production code requires the current water-grid contract.

The first checks found two integration faults: switching implementations left a
stale derived index, and a native early return omitted the insect grid width.
The setter and common width initialization fix those faults. An earlier full run
also exposed the obsolete water adapters; its failed log is retained separately
from the final regression result.

No view or save-schema changes were made. Existing saves remain untouched.
An already-running application retains its mapped native library; restart it to
load the rebuilt extension.

## Reproduction and evidence

```bash
./tools/build_hydro.sh
./tools/check.sh
./tools/run.sh --headless --script res://artifacts/native-animal/benchmark.gd
./tools/run.sh --headless --script res://artifacts/native-animal/compare_golden.gd
```

The committed regression is `tools/check_native_animal_queries.gd`.
`artifacts/native-animal/` retains the experiment plan, profile scripts/results,
paired raw benchmark, exact-golden runner, clean logs and failed intermediate
logs. The golden input remains `artifacts/native-physiology/golden.bin`.
Small evidence copies and hashes are archived under the workspace's
`output/forest-native-animal-20261106/`.

These results establish parity on the tested trajectories and a latency reduction
on this initial world. Population scaling, later ecological states and other
platforms require their own measurements.
