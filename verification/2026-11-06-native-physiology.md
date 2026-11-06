# Batched plant physiology and live home-cover witnesses

6 November 2026. Baseline: `59bb7c7`. Default full world, seed 29017,
RTX 3070 Ti / i5-10600KF / 32 GB RAM, Linux x86_64, Redot 26.3.
The timed work is a headless CPU coupled tick; these figures do not measure FPS.

## Question and experiment

The earlier shelter-witness scout saved about 4% of the full tick. Its profile
placed roughly 135 ms in plants and 162 ms in animals. The next experiment targets
the existing plant-array loops using the project's C++ extension.

Before editing, `artifacts/native-physiology/PLAN.md` declared the success condition:
complete model/RNG and derived-state equality on reference trajectories, conserved
C/N/P, and a whole-tick reduction exceeding the paired null drift. Any changed
state or absent end-to-end gain rejects the candidate. The pre-edit trajectories
were saved before introducing the native branch.

The creative-problem-solving pass produced distinct mechanisms:

- **Change the question:** home validity needs one current qualifying plant, so a
  revalidated witness can replace repeated maximum-quality searches.
- **Change the execution boundary:** move existing arithmetic over dense arrays
  into native batches, retaining resource ownership and stable transaction order.
- **Prove work unnecessary:** use a weather upper bound to skip local sampling.
  The preceding scout found its bound too broad in the default frontal weather;
  that candidate remains excluded.

Batching is the conventional performance baseline. The measured gains below do
not establish that the creativity skill improves results over ordinary profiling.

## What changed

`ForestPlantPhysiologyNative` batches local weather-field interpolation,
transpiration demand, growth/stress/age requests, assimilation, reproduction,
old seed decay, litter commands, occupied recruitment cells and fruit clamping.
Traits are rebuilt from species resources each tick. Recruitment candidate
selection, per-candidate eligibility and RNG calls retain their original control
flow. Windfall, leaf turnover and the existing light kernel retain their paths.

The GDScript implementation remains available through
`trees.use_native_physiology = false`. The home-witness comparison switch is
`animals.use_home_cover_witness = false`. Both default to true and are excluded
from model configuration and saves.

Home witnesses exist only within an animal step. Every hit rereads current water,
plant status, dimensions and position; changing the home invalidates its witness.
An invalid witness triggers the original ordered neighbourhood scan. Public
`home_quality` still calculates the full numerical value.

### Numerical and ownership contract

- Authoritative plant state remains float64; engine Vector2/Vector3 geometry has
  the same single precision as the GDScript reference. Formula and accumulation
  order, runtime `pow`, finite-pool trade order and RNG order are retained.
- The extension is compiled with `-ffp-contract=off` to retain reference rounding.
  Bitwise equality is checked on the current build/platform only.
- Soil remains the C/N/P owner. Its new batch-deposit adapter validates the full
  command input before applying anything, then executes individual deposits in
  order. Three deposits to the same cell remain three separately rounded updates.
- During assimilation, plant arrays are detached and publish after the batch.
  Fungal trade, soil refund and pollination callbacks must use their own state;
  they cannot depend on partially updated plant arrays. The current call graph
  satisfies that contract. Adding such a callback dependency requires revisiting
  the batch boundary.
- All old individuals' seed decay can precede candidate recruitment because
  recruitment reads geometry, water, light and the mother's available seed pool.
  It does not inspect a later mother's seed reserve or the intervening soil litter.
  Deposits and eligible mothers keep ascending original ID order; append-only IDs
  and RNG consumption remain unchanged.

## Final paired measurement

Five modes rotate order with alternate reversal. Each restores the same complete
starting world, executes the real coupled tick, then compares every registered
model snapshot and RNG. Four warm-up rounds are discarded; twelve rounds remain.
The duplicate reference is the null control. No other benchmark runs concurrently.

Median times, milliseconds:

| Mode | Full tick | Plants | Animals |
|---|---:|---:|---:|
| Reference | 351.031 | 133.788 | 159.910 |
| Native plants | 264.150 | 47.443 | 159.534 |
| Home witness | 334.753 | 133.031 | 144.696 |
| Both, production defaults | 249.552 | 47.585 | 144.798 |
| Duplicate reference | 350.394 | 133.845 | 159.488 |

Both changes reduce median elapsed time by **28.9%**, equivalent to **1.407×**
throughput in this assay. Median paired saving is 101.858 ms. Null paired deltas
range from −5.103 to +18.578 ms, with median −0.591 ms. Both-mode observed full-tick
times range from 247.931 to 265.725 ms. This establishes a substantial gain on this
initial world; different population sizes and later ecological states need their
own measurements.

Plant subphase medians:

| Subphase | Reference ms | Both ms | Ratio |
|---|---:|---:|---:|
| Growth/stress requests | 18.380 | 2.010 | 9.14× |
| Assimilation/reproduction | 31.489 | 4.914 | 6.41× |
| Seed/recruit finish | 28.425 | 5.773 | 4.92× |
| Transpiration demand | 5.856 | 1.724 | 3.40× |
| Windfall, retained | 19.674 | 19.558 | 1.01× |

Weather sampling precedes the nested plant timers; its gain is included in the
plants/full-tick totals. Independently taken phase medians need not sum to the
median of the full tick. Tenfold acceleration of the full tick was not achieved.
The remaining dominant phases are animals (~145 ms), habitat (~36 ms), and
windfall within plants (~20 ms).

## Verification

- Pre-edit golden trajectories: six consecutive ticks in ordinary weather and
  six in forced rain, replayed through retained reference and native paths:
  **24 complete model/RNG, light, cover-column and ecosystem-budget comparisons**.
  All match exactly after the seed extension.
- `tools/check_native_plant_physiology.gd`: **24 paired trajectory comparisons**
  across eight scenarios: wet, zero water-clock advance, winter, flooding,
  funded seeds, fallen-log seeds, annual season-end death and implicit soil.
  It checks C/N/P budgets, uniform/nonuniform/clamped weather interpolation,
  ordered trade/refund/pollination callbacks, detached arrays and rejection of
  malformed/nonfinite inputs before the tested owner mutations.
- Every timed round compares all five modes' full model states and RNG.
- Production witness regression: 13 targeted cases, including cache hits, home
  relocation, moved/shrunken/removed plants, flood/dry transitions, late animal
  IDs and calls outside a movement step; all match the full-quality predicate.
- `./tools/check.sh`: PASS, 46 guarded engine scenarios plus hydrology, fungi
  and soil native suites. The added witness regression was rerun separately after
  that full suite; its log is clean. Subsequent source edits only add comments,
  documentation and tests and do not change the timed implementation.

No view code or save schema changed. Current saves are left untouched. Rebuild
the extension and restart the application to load it; an already running process
retains its mapped library.

## Reproduction and retained evidence

```bash
./tools/build_hydro.sh
./tools/check.sh
./tools/run.sh --headless --script res://artifacts/native-physiology/benchmark.gd
./tools/run.sh --headless --script res://artifacts/native-physiology/compare_golden.gd
```

Experiment harnesses, raw final timings and clean logs live in
`artifacts/native-physiology/`. The original `golden.bin` was captured at the stated
baseline; do not regenerate it with the optimized code as an equivalence test.
The recoverable pre-edit files are under
`/run/media/pavel/Storage/Yandex.Disk/OpenClaw-workspace/output/forest-native-physiology-20261106/baseline/`.
A checksum-indexed evidence copy of the small harnesses/reports is retained next
to that baseline. Large generated golden data remain in the experiment directory.
