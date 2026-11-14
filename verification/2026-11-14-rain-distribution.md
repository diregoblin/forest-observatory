# Repeating rain chains · 2026-11-14

Pavel reported rain falling in repeated chains, with a screenshot. The starting
application revision was `773b325`; unrelated edits in `docs/development.md` and
`docs/game-idea.md` were preserved. No user save, running scene, engine or service
was changed during the fix.

## Cause and correction

`shaders/precipitation.gdshader` previously generated each coordinate with
`fract(sin(id * 127.1 + 311.7) * 43758.5453)`, where `id` was the floating-point
emission counter plus a seed. GPU floating-point arithmetic lost randomness as
the counter grew. Repeated spawn positions produced visible chains of drops.

Direct execution of the original initializer on the RTX 3070 Ti, with seed 2913:

| First emission counter | Samples | Unique XYZ positions, old | Corrected |
|---|---:|---:|---:|
| 100,000 | 4,096 | 55 | 4,096 |
| 16,777,216 | 4,096 | 1 | 4,096 |

The shader now uses a 32-bit PCG integer sequence seeded by `NUMBER ^ RANDOM_SEED`.
Separate draws supply XYZ, speed variation and the intensity-thinning threshold.
Only the final upper 24 bits are converted to a float in [0, 1). The emission
volume, particle count, lifetime, wind response, rain masks and water model are
unchanged. Snow shares this initializer and receives the same distribution fix.

## Checks

- `tools/check_rain_distribution.gd` extracts the production initializer and
  executes it on an actual Vulkan compute device. All 12 cases (three seeds;
  counters 0, 100,000, 1,000,000 and 16,777,216) retained all 4,096 unique positions.
  XYZ and thinning histograms stayed within 0.013184 of the expected 0.125 bin
  fraction (acceptance bound 0.035). Bounds, fall-speed range, deterministic
  replay and changed seeds passed. The old initializer fails the same uniqueness
  criterion, serving as a negative control.
- `tools/preview_rain_distribution.gd` rendered both initializers in the actual
  forest at 960 × 600, Forward+, on NVIDIA RTX 3070 Ti. Identical seed and counter
  offset 100,000, uniform rain and disabled wind isolate placement. Inspection
  of saved frames reproduced the old chains and confirmed scattered drops after
  the fix. Twenty-four frames per version were saved. Pause and byte-identical
  authoritative model snapshots passed; spatial rain/wind were reenabled for
  the final production-shader smoke check.
- Existing `tools/check_rain_wind_render.gd` passed: east/west image drift
  +16 / −19 px; sheltered drift +3 px; disabled-wind control 0 px.
- All three GPU runs used `preview_isolated.sh`, Dummy audio, hidden X11 and the
  existing 75 °C guard. Logs identify NVIDIA Forward+, with no shader errors.
  The existing Terrain3D unsaved editor-texture warning remains in the full-scene
  fixture. No model/interface change required the full ecological test suite.

Commands:

```bash
./tools/preview_isolated.sh --script res://tools/check_rain_distribution.gd
./tools/preview_isolated.sh --script res://tools/preview_rain_distribution.gd
./tools/preview_isolated.sh --script res://tools/check_rain_wind_render.gd
```

Evidence: `artifacts/rain-distribution/report.json`, `preview.json`,
`legacy-012.png`, `fixed-012.png`; `artifacts/fronts/rain-wind.json`.
The numerical failure count is measured on this GPU/driver. Other devices may
lose precision differently; retaining the emission counter as an integer avoids
this floating-point counter/hash path. Reopening the project loads the fix into
the interactive scene; no world regeneration is needed.
