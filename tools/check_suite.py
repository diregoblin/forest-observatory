"""The headless regression suite: each check owns its command, log, and receipts."""
import json
from dataclasses import dataclass
from pathlib import Path
import subprocess
import sys


ROOT = Path(__file__).resolve().parents[1]


@dataclass(frozen=True)
class Check:
    log: str
    command: tuple
    reports: tuple
    marker: str = ""


def script(name, seconds, *args, log=None, reports=None, marker=""):
    stem = name.replace("_", "-") + "-check"
    command = ("timeout", str(seconds), "./tools/run.sh", "--headless", "--script",
               f"res://tools/check_{name}.gd", *(("--", *args) if args else ()))
    return Check(log or stem, command, (stem,) if reports is None else reports, marker)


def scene(name, seconds, *, report=None, log=None):
    stem = report or (name + "-check")
    return Check(log or stem, ("timeout", str(seconds), "./tools/run.sh", "--headless",
                               "--", "--check-" + name), (stem,))


# Report and log names below omit .json and .log respectively.
CHECKS = (
    script("beaver_hydro", 60),
    script("beaver_fauna", 60),
    script("beaver_wood", 60),
    script("beaver_world", 100, "--floodplain", log="beaver-world-regression",
           reports=("beaver-world-floodplain-check",)),
    script("floodplain_entry", 60, log="beaver-entry", reports=(), marker="FLOODPLAIN_ENTRY passed"),
    script("language", 60, reports=(), marker="LANGUAGE passed"),
    script("model_commands", 30, reports=(), marker="MODEL_COMMANDS passed"),
    script("spring", 45),
    script("water", 90),
    script("water_chunks", 30),
    script("soundscape", 30, reports=(), marker="SOUNDSCAPE passed"),
    script("native_plant_light", 45),
    script("native_plant_physiology", 45),
    script("native_animal_queries", 45),
    script("timeline_debt", 90),
    script("contracts", 30, log="contracts", reports=("contracts",)),
    script("terrain_upgrade", 30),
    script("canopy", 30),
    script("herb_geometry", 30),
    script("plant_lod", 30),
    script("fronts", 60),
    script("spatial_rain", 45),
    script("wind", 45),
    script("ecology", 90),
    script("fungi", 90),
    script("understory", 90),
    script("ecosystem", 45),
    script("bird_flight", 25),
    script("fauna_geometry", 40),
    script("alarm_trails", 40),
    script("animals", 45),
    script("animal_fastpath", 45),
    script("dense_bins", 45),
    script("animal_spawn", 45),
    script("population", 45),
    script("animal_behaviour", 45),
    script("weather_habitat", 45),
    script("wild_understory", 60),
    script("initial_deadwood", 45),
    script("place_memory", 45),
    script("soil_layers", 30),
    script("fungi_maps", 90, "--check-fungi-maps", marker="FUNGI_MAPS ",
           reports=("fungi-maps/report", "fungi-maps/headless-report")),
    scene("soil-layers", 45, report="soil-layers-controls"),
    script("detail_distance", 30),
    script("site_surface", 45),
    script("smooth_motion", 45, log="smooth-motion-headless", reports=("smooth-motion/headless-report",)),
    script("animal_motion", 20),
    script("short_animal_motion", 25),
    script("fungus_pick", 45),
    script("observation", 30),
    scene("worker", 45),
    scene("boars", 90),
    scene("food-web", 90),
    scene("world", 180),
    scene("controls", 90, log="smoke", report="controls"),
    script("restoration", 120, "--valley", "--beaver-bed", log="beaver-valley-bed-check",
           reports=("beaver-valley-bed-check",)),
    script("restoration", 180, log="restoration-check", reports=("restoration-wasteland-check",)),
)


def require_pass(report):
    try:
        data = json.loads(report.read_text())
    except (OSError, ValueError) as error:
        raise ValueError(f"missing or invalid report {report}: {error}") from error
    if not isinstance(data, dict) or data.get("passed") is not True:
        raise ValueError(f"{report}: expected top-level passed: true")


def run_check(check, project=ROOT):
    artifacts = project / "artifacts"
    reports = [artifacts / (stem + ".json") for stem in check.reports]
    for report in reports:
        report.unlink(missing_ok=True)
    log = artifacts / (check.log + ".log")
    with log.open("w") as output:
        result = subprocess.run(check.command, cwd=project, stdout=output, stderr=subprocess.STDOUT)
    if result.returncode != 0:
        raise RuntimeError(f"{log}: check exited with status {result.returncode}")
    for report in reports:
        require_pass(report)
    contents = log.read_text(errors="replace")
    if "ERROR:" in contents:
        raise ValueError(f"{log}: engine reported ERROR:")
    if check.marker and check.marker not in contents:
        raise ValueError(f"{log}: missing {check.marker!r}")


def main():
    artifacts = ROOT / "artifacts"
    # The shell redirects the native tools' stdout, so each report is already fresh.
    for name in ("native-check", "fungi-native-check", "soil-native-check", "restoration-native-check"):
        require_pass(artifacts / (name + ".json"))
    # Import is not a simulation: the headless editor can report RID leaks on exit.
    log = artifacts / "import.log"
    if any(issue in log.read_text(errors="replace") for issue in ("SCRIPT ERROR", "Failed to load")):
        raise ValueError(f"{log}: script or resource import failed")
    for check in CHECKS:
        run_check(check)
    print("PASS: hydrology, shared soil, plant/fungi/animal models, observer, whole-world save and controls")


if __name__ == "__main__":
    try:
        main()
    except (RuntimeError, ValueError, OSError) as error:
        sys.exit(str(error))
