# Restoration loop · 2026-11-14

First playable slice requested by Pavel: scenario selection, local interventions,
seasonal observation, coupled mobile soil and a vegetated wetland. Starting
revision: `c3b2eee`. The existing game-idea draft and its development-doc link
were preserved; the draft now records the implemented slice. Work remains local.
No user save, running desktop scene, engine installation or service was changed.

## Delivered path

- `tools/run.sh` opens `start.tscn`: select Тихая долина or Запустение, start a
  world or continue that scenario's saved world. The original observation scene
  remains directly available as `main.tscn`.
- Fieldwork starts in walking mode near a lowland wetland. A compact tool list
  selects observation, planting, mulching, collecting litter, placing or removing
  a short hydraulic barrier. Actions use a terrain hit within 12 m. Seedlings,
  organic matter and barrier slots are finite.
- A cancellable transition advances to the next seasonal boundary using every
  original coupled fixed tick. One worker owns each bounded batch and the model
  clock. Controls, saving and picking join before model access; views receive
  completed state.
- Game scenarios add sedge and reed through the shared plant resource pipeline.
  Water saturation influences their stress and recruitment through shared traits.
  Initial wetland water is part of the initial water stock.
- A finite mobile substrate layer follows internal water fluxes, with roots and
  vegetation reducing erosion. Soil C/N/P move between actual coarse/fine owners
  along the same transfers. Root influence and organic C modify infiltration.
  The water bed, rendered terrain and plant positions receive the same offset.
- Each scenario has its own transactional save including inventory, barriers,
  substrate and coupled models. The old `observatory-world-v1.bin` is untouched.

## Numerical checks

The existing full `tools/check.sh` regression completed successfully; log:
`artifacts/restoration-suite.log`. After the final shared-trait/crest changes,
contracts and native plant physiology were rerun successfully. The new native
and restoration checks were also run directly, and added to `tools/check.sh`.

`native/build/restoration_checks` passed:

- Zero-flow null control; stronger root influence reduces transport.
- Donor positivity under large requested steps and conservative bedload transfer.
- Independently expected coarse/fine C/N/P transfers, including fresh litter.
- Atomic rejection of invalid summed donor fractions.
- Infiltration modifier changes the touched flow while preserving water balance.
- Constant-offset ground resampling control.

`tools/check_restoration.gd` passed separately for both scenarios:

| Fixture | Initial plants | Wetland plants / wet-dry controls | Transported substrate during fixture |
|---|---:|---:|---:|
| Запустение | 779 | 486 | 1801.074 kg |
| Тихая долина | 13347 | 998 | 1729.018 kg |

The transported amount is a fixture diagnostic, not a calibrated field rate.
Both runs checked finite intervention supplies, actual litter/mulch transfers,
barrier addition/removal, deterministic saved continuation, atomic rejection of
inconsistent saves, a real seasonal transition and cancellation back to walking.
Water closure stayed within 1e-6 m³ and C/N/P closure within 1e-4 kg. Wet/dry
plant controls use identical demands/supplies with evaporation disabled.

Evidence: `artifacts/restoration-native-check.json`,
`restoration-wasteland-check.json`, `restoration-valley-check.json`,
`restoration-contracts-final.log`, `restoration-physiology-final.log`.

## Actual interface and presentation

`tools/preview_restoration_ui.gd` passed in an isolated X11 server with Forward+
on **NVIDIA GeForce RTX 3070 Ti**. The fixture used native dropdown input and
actual click routing for scenario selection, planting, mulching, a barrier,
seasonal observation, save-and-menu and continue. It checked that modal/native
popups block physical-key walking and exercised a 1024 × 640 window. Both
scenario launches and the threaded seasonal path passed.

Eight post-draw captures in `artifacts/restoration-ui/` cover the menu,
wasteland fieldwork, seedling, barrier, timelapse, next season, smaller window
and valley wetland. The final menu, fieldwork/barrier and smaller-window images
were inspected. An earlier background import issue, baked screenshot HUD and
overlapping toast were corrected before the accepted run.

Evidence: `artifacts/restoration-ui/report.json`,
`artifacts/restoration-ui-accepted.log`. All engine runs used the existing GPU
guard with its unchanged 75 °C limit. No software-renderer fallback occurred.
Runtime test logs have no `ERROR`; the existing Terrain3D unsaved-editor-texture
warning remains. `git diff --check` passed.

## Interpretation limits

This is a playable prototype with numerical conservation checks. Root influence
is derived from live plant footprints; it has no separate root biomass or root
architecture. Eroded material deposits immediately in a neighboring cell, with
closed sediment boundaries. Suspended load, grain sorting, bank collapse and
dissolved transport are absent. The wetland has sedge/reed and inundation
responses; peat formation and anaerobic chemistry are absent.

The existing distinct hydrological, solar and biological timescales remain.
A seasonal transition is an accelerated ecosystem scenario. It does not
establish an annual watershed water budget or calibrated restoration outcomes.
See `docs/restoration.md` for controls, assumptions and reproducible commands.
