# Forest Observatory · Quiet Valley

**English** · [Русский](README.ru.md)

A first-person forest simulation built with Redot and Terrain3D. Wade across a stream, plant a stand of alder or follow a beaver carrying branches to the sound of running water. The terrain you walk on is also the catchment that supplies the forest.

![Forest Floodplain in the running game](art/menu/floodplain.png)

## Try it

- **Forest Floodplain** — start near a beaver lodge. Find a riffle by ear. Press **L** over dry ground to play a decoy stream and watch where the family takes its wood.
- **Quiet Valley** — fly up to a spring in a side ravine, trace the water into the main channel and inspect the soil beneath the trees.
- **Barren Slopes** — slow the runoff, move leaf litter and plant the first seedlings. Advance to the next season to see what survives.

[Field guide and controls](docs/guide.en.md) · [Hydrology and numerical checks](native/README.md) · [Russian model reference](docs/models.md)

## Run from source

Tested on **Linux x86_64, Redot 26.3, Vulkan Forward+ and NVIDIA**. Install the Redot editor separately. Building the native extension requires Git, CMake, a C++17 compiler and Python 3. The first build downloads a pinned revision of `redot-cpp`.

```bash
git clone https://github.com/diregoblin/forest-observatory.git
cd forest-observatory
export REDOT_BIN=/absolute/path/to/redot.linuxbsd.editor.x86_64
./tools/build_hydro.sh
./tools/run.sh --headless --editor --import --quit
./tools/run.sh
```

Use the top-right language button on the start screen for **English** or **Русский**. Your choice persists independently of your worlds. For a one-off choice, run `./tools/run.sh -- --language=en` or `--language=ru`.

The launcher checks NVIDIA temperature telemetry before and during play. It stops the process at 75 °C or if telemetry disappears. This is a conservative project limit, not a hardware shutdown threshold.

## What the forest models

Surface water, groundwater, soil, plants, animals and fungi advance together. Plants use local water and nutrients. Animals forage, leave tracks and return matter to the soil. Different clocks let you watch a day and a growing season without accelerating stream physics by the same factor. Parameters are illustrative; numerical conservation alone does not validate predictions about a real forest.

The main valley covers 512 × 512 m. The smaller 128 × 128 m floodplain uses the same water solver. Foam and the sound of the stream respond to discharge and water-level differences. Ripples from wading or swimming are visual; they do not move water in the solver.

## Development

- `./tools/check.sh` builds the native code and runs the headless regression suite.
- [Language files and preview checks](docs/guide.en.md#checking-a-translation)
- [Development notes](docs/development.md), [plant and animal resources](docs/species.md), [animal movement](docs/animal-motion.md), [restoration](docs/restoration.md) and [verification notes](verification/) are primarily in Russian.

## Licence

Original code and documentation: [MIT](LICENSE). See [third-party licences and scientific sources](docs/development.md#лицензии-и-атрибуция). If you build something with the observatory, we would love to see it in [Issues](https://github.com/diregoblin/forest-observatory/issues).
