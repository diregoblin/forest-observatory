# Beaver family · presentation check, 2026-12-01

> Historical 36-bundle prototype (`d9a97d0`). The current [ecosystem experiment](beaver-ecosystem.md) uses real tree reserves and different starting sites. Run that revision for the exact timings below.

In a new valley, **Камера ▾ → Бобры** cycles through living individuals. The usual
follow button tracks the displayed body. Underwater feet, paddle tails and the
first submerged branches are not meant to pierce the rendered water surface.

The preview runs the default valley on its real terrain and native water grid and
steps water and animals; it never moves the animals, edits a crest or plants a
branch for the camera. It uses the same water, animal, wood and picking views as
the live scene. Only the small terrain backdrop and light are simplified. The
renderer was Forward+ on **llvmpipe (LLVM 23.1.4)**, not the occupied NVIDIA GPU.

- [Three swimmers, first model tick](../docs/images/beaver-family.png).
- [First placement, tick 3](../docs/images/beaver-branches.png).
- [Same tick and camera, water hidden to expose the four bundles](../docs/images/beaver-cutaway.png).
- [Machine report](../artifacts/beaver-live/report.json). Drawing and picking are
  exercised with the animal view detached from the model. Branch placement and
  swimming are actual simulation outcomes, not animations that spend material.

Run in a separate X server without changing the desktop or selecting the NVIDIA
card (examples assume the project and Mesa driver paths on this machine):

```sh
VK_DRIVER_FILES=/usr/share/vulkan/icd.d/lvp_icd.json FOREST_REQUIRE_SOFTWARE=1 LP_NUM_THREADS=3 \
  tools/preview_isolated.sh --render-thread safe --single-threaded-scene \
  --rendering-method forward_plus --resolution 720x450 --script res://tools/preview_beaver_live.gd
```

This is not a measurement of full-canopy frame time. The attempt to draw the
entire Terrain3D scene with the software driver crashed inside the renderer;
the real-time full-scene GPU view was not tested during the other compute job.

## Live agents and speaker control

With the default family and walking enabled, the test selected the nearest initially dry face at least 5 m away: 6 m from the first founder. After 14 ticks, no speaker: 0 of 14 deliveries to that face; speaker on: 4 of 12. It remained dry in both worlds. This matched-time check exercises agents and the portable speaker; the fixed-budget protocol tests hydraulic storage separately. Repeat with `./tools/run.sh --headless --script res://tools/check_beaver_speaker.gd`.
