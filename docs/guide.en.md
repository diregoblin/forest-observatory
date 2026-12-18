# Field guide to Forest Observatory

[Build and run](../README.md#run-from-source) · [Русский](guide.md)

## First walk

Choose **Forest Floodplain → New game**. Turn up the sound. The family lives close to the water, so you can usually hear the stream before you see it. The stream takes a few seconds to get going.

1. Hold the **right mouse button** to look around. Use **WASD** to move. Walk towards the water, then turn a shoulder to it: you should hear which way the current runs loudest.
2. At the edge, look down. Step into the shallows and back out. Listen for the change from leaf litter to splashes, and watch the rings spread from your last few steps.
3. Choose **Camera → Beavers**. Left-click an animal in **Observe** mode to read its card. **C** follows it; move the camera or press **C** again to stop. The camera menu also takes you back to the lodge.
4. To slow things down, press **Space**. You can still look around, inspect objects and read the maps. Resume to let the water and animals move.

![Inspecting a beaver in Forest Floodplain](images/beaver-en.png)

## A field experiment

Save with **F5**. Point at dry ground within 18 m of a beaver and press **L** to place a speaker. You can reach 12 m while walking, or use flight. The marker plays running water without wetting the ground. Watch whether the beavers carry branches there. Their supply comes from trees they cut, so a trip can take time. Press **L** again to remove the speaker.

Reload with **F9** to compare the same world without the decoy. Branch bundles rest on the changing bed. A barrier you place instead retains its original crest height. Inspect a bare patch in **Observe** mode to sample local depth, or press **V** for an overview.

## Grow a forest

Start **Barren Slopes**. Choose a tool in the lower bar, then left-click nearby ground while walking. Switch back to **Observe** to inspect a plant or animal.

- **Plant** lets you choose a species. Check the remaining seedlings, distance from other plants and water depth.
- **Gather litter** transfers fresh litter from the soil to your inventory. **Mulch** moves available organic matter back to the soil.
- **Place barrier** slows runoff across a short stretch of ground. **Remove barrier** frees a slot. You can have up to twelve of these small barriers at a time.
- **Next season** simulates the intervening time. **Return to walk** stops the time lapse at the state reached so far. This is different from **T**, which previews seasonal light and colour while the models remain paused.

## Controls

| Action | Control |
|---|---|
| Move / move faster | WASD / Shift |
| Look around / release the pointer | Hold / release the right mouse button |
| Fly or walk; change altitude in flight | P or Camera; Q / E |
| Jump to a viewpoint | Camera menu or 1–9 |
| Inspect or use the selected tool | Left-click |
| Follow the selected animal | C or Follow |
| Pause; change world speed | Space; ×1, ×2, ×4 or ×8 |
| Override precipitation temporarily | R |
| Toggle the main channel barrier | B |
| Place or remove the beaver speaker | L |
| Water and soil / nearest fungal plot | V / G |
| Preview the seasons and return | T repeatedly |
| Save / load this world | F5 / F9 |
| Hide or show the interface | F |
| Open or close the menu | Esc |

## Read the landscape

In **Quiet Valley**, select **Camera → Quiet spring** to visit the head of a small ravine near x = 174 m, z = 92 m. Press **V** and compare **Surface water**, **Water sources** and **Groundwater discharge**. North is up; x increases to the right and z downwards. Hover over the inset map for a cell value and size. The colour scale clips at its limits; the numbers do not.

| Layer | Interpretation |
|---|---|
| Surface water | Depth above the bed, mm |
| Topsoil, root zone, groundwater | Equivalent depth of stored water per unit ground area, mm |
| Groundwater discharge | Simulated return of groundwater to the surface, mm/h |
| Water sources | Prescribed external inflow per cell, L/s |
| Organic and labile C/N/P, mineral N/P | Element stock in g/m², not concentration |
| Fresh litter C | Part of organic C, not an extra stock |

The spring supplies 40 L/s from outside the simulated region. Unlike groundwater discharge, that flow is prescribed. In the main valley, soil cells are 4 m across, refined to 25 cm within the fungal plots. Water stays on its own grid. **G** shows mycelium above and available carbon below for the nearest plot. A visible mushroom can represent a cluster; the field stores its biomass.

## Time, weather and performance

At ×1, if the machine keeps up, one real second advances water by one second, sunlight by 360 seconds and biology by 13,140 seconds. A solar day takes four minutes and a biological year takes forty. Under load the coupled world slows as a whole. **Menu → Observations** shows the achieved speed.

Rain follows moving clouds. Pressing **R** can change regional precipitation before the shower reaches you. Snow is tracked as water equivalent. Frozen soil and river ice are outside the model. **Menu → Display** controls the frame limit, bank detail, grass lighting, cloud shadows, volumetric lighting and shadow quality. Compare settings from one paused viewpoint.

## Save and switch languages

**F5** saves the coupled world, selection, camera, speed and pause state. **F9** restores it. Each menu scenario has one slot in Redot's `user://` directory: `restoration-<scenario>-v1.bin`. Copy the file elsewhere before overwriting an important experiment. A world with incompatible terrain or model settings is rejected without replacing the current world.

Choose **Menu → World → Save and return to main menu**. Switch between English and Russian at the top right, then use **Continue** on the same map. Language is a separate local preference in `forest-language.cfg`.

## Checking a translation

Russian source strings are the keys in [i18n/en.po](../i18n/en.po). Translate format strings before inserting numbers and names. Preserve the order and type of format tokens. Species IDs and world files stay language-independent.

```bash
msgfmt --check -o /dev/null i18n/en.po
./tools/run.sh --headless --script res://tools/check_language.gd
mkdir -p artifacts/banks/isolated
XDG_DATA_HOME="$PWD/artifacts/banks/isolated" ./tools/preview_isolated.sh --script res://tools/preview_language.gd
```

The graphical test needs Xvfb and XTest. It writes test preferences and a save only in the isolated directory. The headless test does not write either.
