# Boars scenario: avoid rebuilding immutable display geometry on load

On an i5-10600KF, Redot 26.3 stable `85e520394`, the **unchanged** headless
boars scenario fell from **83.577 s to 37.586 s (2.22×; −55%)** in consecutive
wall-clock runs. This is a whole-fixture / repeated-load result, not a claim
about FPS or tick throughput. Other desktop/user processes remained running.

## Reproduction

Compare commit `ca668af` to this change, using the same editor and native
`libforest_hydro.so` (SHA-256 `041702b030cd7c757520cc813e5d4eeeb38812d0a4bdc14244579cd324e334b7`
in both runs). Each checkout was imported before timing. Use a fresh save
directory for each run and leave the watchdog enabled:

```sh
XDG_DATA_HOME="$(mktemp -d)" tools/run.sh --headless --editor --import --quit
time XDG_DATA_HOME="$(mktemp -d)" tools/run.sh --headless -- --check-boars
```

Both runs used the default 12,963-plant world, same seed, all eight successful
restores plus the rejected corrupt save, and both complete 40-tick trajectories.
The original suite's **90 s deadline** and all its boar assertions are unchanged.
A second candidate run took 36.566 s. The baseline profile (timing markers in
a diagnostic copy, not used for the comparison) took 77.5 s: about 44.5 s in
the eight restores, versus 17.4 s in the two sets of ticks.

## What changed and what was checked

- Plant geometry, LoD meshes and decoded impostor atlases live with the
  species catalogue. A save with identical per-ID species/tile layout retains
  its existing batches. Every restore still resets falls, wind shelter,
  submitted poses, bounds and picking state. Moving to another tile or changing
  species/population rebuilds the membership rather than reusing stale slots.
- A stable animal ID keeps its individual mesh only if its immutable species
  definition and copied phenotype still match. Changed or removed suffixes
  retire their geometry; submitted animation/selection state is reconstructed.
- The scenario receipt was byte-identical. In a separate run on each revision,
  inserted `FileAccess.open(..., FileAccess.WRITE).store_var(next.models)`
  immediately after the existing `next = w._world_snapshot()` in the boar fixture.
  All authoritative model data after the first 40 ticks matched **byte for byte**:
  12,215,512 bytes, SHA-256
  `f7cb0d8c8b74efdc06c30a8069f949b0987fc3be854cdd5d2f579b512bf7b893`.
  Timing used the original uninstrumented fixture.
- Regression coverage: `tools/check_plant_lod.gd` exercises retained batches and
  moved IDs at an unchanged model clock, including submitted geometry and LoDs.
  `tools/check_fauna_geometry.gd` checks in-place genotype changes on a retained
  ID against fresh geometry; unchanged IDs keep their mesh.

Rollback: revert this optimization commit; no save format or model state changed.
