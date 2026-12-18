#!/usr/bin/env python3
"""Render original loop beds and short Foley. Python 3 + FFmpeg/libvorbis.

The loops are circular, including the tails of individual impulses. No runtime
synthesis load, network, recordings or external samples. Artistic scales.
"""

from array import array
from math import exp, sin, sqrt, tanh, tau
from pathlib import Path
from random import Random
from subprocess import run
import sys
import wave

RATE = 32000
OUT = Path(__file__).resolve().parents[1] / "art" / "sound"


def normalize(samples, rms):
    scale = rms / sqrt(sum(x * x for x in samples) / len(samples))
    return [x * scale for x in samples]


def band(rng, count, lo, hi):
    """One-pole diffuse band, warmed from the actual end of the loop."""
    raw = [rng.uniform(-1, 1) for _ in range(count)]
    out = []
    a, b = (1 - exp(-tau * f / RATE) for f in (lo, hi))
    low = high = 0
    for x in raw[-RATE // 8 :] + raw:
        high += b * (x - high)
        low += a * (high - low)
        out.append(high - low)
    return normalize(out[-count:], 1.0)


def burst(rng, out, start, gain, decay, hz, rise=0.0, noise=0.0):
    """Damped resonance with a little upward chirp, or filtered impact."""
    n = int(RATE * 6 * decay)
    phase = sample = 0
    for i in range(n):
        age = i / (decay * RATE)
        phase += tau / RATE * hz * (1 + rise * age)
        if noise:
            sample += noise * (rng.uniform(-1, 1) - sample)
        envelope = (1 - exp(-age * 12)) * exp(-age)
        out[(start + i) % len(out)] += gain * envelope * (sin(phase) + sample)


def water(rng, count, torrent):
    # Bursts of entrained air with a log spread of resonant radii. A scattering
    # of low notes amidst the much more numerous tiny, bright bubbles.
    bed = band(rng, count, 105, 640) if torrent else band(rng, count, 420, 2100)
    fine = band(rng, count, 1000, 4900)
    out = [0.0] * count
    for _ in range(int(count / RATE * (165 if torrent else 43))):
        first = rng.randrange(count)
        hz = 290 * 2 ** rng.uniform(0, 4.3)
        loudness = rng.uniform(0.25, 1) ** 2
        for _ in range(rng.randint(2, 9)):
            freq = hz * rng.uniform(0.8, 1.4)
            burst(
                rng,
                out,
                first + rng.randrange(3000),
                loudness * rng.uniform(0.25, 1),
                min(0.017, 10 / freq),
                freq,
                rng.uniform(0.012, 0.07),
                0.5,
            )
    air = normalize(out, 0.17 if torrent else 0.57)
    return [
        (0.83 if torrent else 0.81) * b + 0.28 * h + a
        for b, h, a in zip(bed, fine, air)
    ]


def foliage(rng, count, wet):
    # Independent stereo foliage layers. Scatter clusters instead of a uniform
    # white-noise hiss; wet strikes have a short pitched component.
    low = band(rng, count, 185 if wet else 310, 1350)
    high = band(rng, count, 1750, 6200)
    out = [0.0] * count
    for _ in range(int(count / RATE * (530 if wet else 57))):
        start = rng.randrange(count)
        if wet:
            freq = 350 * 2 ** rng.uniform(0, 4.0)
            burst(
                rng,
                out,
                start,
                rng.random() ** 3,
                rng.uniform(0.001, 0.006),
                freq,
                -0.025,
                0.83,
            )
        else:
            for _ in range(rng.randint(4, 14)):
                burst(
                    rng,
                    out,
                    start + rng.randrange(4300),
                    rng.random(),
                    rng.uniform(0.001, 0.009),
                    0,
                    noise=0.7,
                )
    taps = normalize(out, 0.65 if wet else 0.31)
    return [l + h * (0.72 if wet else 0.43) + t for l, h, t in zip(low, high, taps)]


def step(rng, medium):
    out = [0.0] * int(0.59 * RATE)
    for t, gain in [(0.008, 1), (0.103, 0.56)]:
        base = int(t * RATE)
        burst(rng, out, base, gain, 0.026, 88, -0.12, 0.065)
        for _ in range(58):
            at = base + int((rng.random() ** 2) * RATE * 0.12)
            if medium == "wade":
                burst(
                    rng,
                    out,
                    at,
                    gain * rng.random() * 0.19,
                    rng.uniform(0.004, 0.013),
                    290 * 2 ** rng.uniform(0, 3.7),
                    0.055,
                    0.58,
                )
            else:
                burst(
                    rng,
                    out,
                    at,
                    gain * rng.random() * 0.62,
                    rng.uniform(0.004, 0.021),
                    0,
                    noise=0.08 if medium == "snow" else 0.31,
                )
    return out


def treefall(rng, impact):
    """Creasing fibres, then a separate crown, trunk and twig landing."""
    count = int((1.6 if impact else 1.08) * RATE)
    out = [0.0] * count
    coarse = band(rng, count, 55, 270)
    fine = band(rng, count, 1150, 5400)
    if impact:
        # The tip brushes the ground first. The trunk bounces off the litter.
        for i in range(count):
            t = i / RATE
            brush = (1 - exp(-48 * t)) * exp(-4.6 * t)
            thud = 0.0
            for at, gain in [(0.063, 1.0), (0.177, 0.44), (0.268, 0.21)]:
                age = max(0.0, t - at)
                thud += gain * (1 - exp(-190 * age)) * exp(-18 * age)
            out[i] = 0.35 * brush * fine[i] + (1.27 * thud + 0.24 * brush) * coarse[i]
        burst(rng, out, int(RATE * 0.064), 0.91, 0.052, 91, -0.14, 0.11)
        groups = [(0.008, 1), (0.085, 0.8), (0.14, 0.52), (0.34, 0.4), (0.56, 0.22)]
    else:
        for i in range(count):
            t = i / RATE
            strain = (1 - exp(-15 * t)) * (1 - i / count) ** 1.3
            out[i] = 0.26 * strain * coarse[i] * sin(tau * t * (173 - 56 * t))
        groups = [(0.01, 0.75), (0.164, 0.47), (0.293, 1), (0.37, 0.69), (0.711, 0.4)]
    for t, gain in groups:
        start = int(t * RATE)
        for _ in range(13):
            at = start + int(RATE * 0.135 * rng.random() ** 2)
            burst(
                rng,
                out,
                at,
                gain * rng.uniform(0.36, 1.1),
                rng.uniform(0.003, 0.019),
                0,
                noise=rng.uniform(0.32, 0.84),
            )
        burst(rng, out, start, 0.46 * gain, 0.012, rng.uniform(130, 320), -0.055, 0.3)
    return out


def save(name, channels, loop=True, rms=None):
    samples = array("h")
    if rms is None:
        rms = 0.17 if loop else 0.105
    for frame in zip(*(normalize(c, rms) for c in channels)):
        samples.extend(round(30000 * tanh(x)) for x in frame)
    if sys.byteorder != "little":
        samples.byteswap()
    if loop:
        run(
            [
                "ffmpeg",
                "-v",
                "error",
                "-y",
                "-f",
                "s16le",
                "-ar",
                str(RATE),
                "-ac",
                str(len(channels)),
                "-i",
                "-",
                "-c:a",
                "libvorbis",
                "-q:a",
                "5",
                str(OUT / (name + ".ogg")),
            ],
            input=samples.tobytes(),
            check=True,
        )
    else:
        with wave.open(str(OUT / (name + ".wav")), "wb") as clip:
            clip.setparams((len(channels), 2, RATE, 0, "NONE", ""))
            clip.writeframes(samples.tobytes())


if __name__ == "__main__":
    OUT.mkdir(exist_ok=True)
    rng = Random(3187)
    save("brook", [water(rng, RATE * 13, False)])
    save("rush", [water(rng, RATE * 11, True) for _ in range(2)])
    save("leaves", [foliage(rng, RATE * 17, False) for _ in range(2)])
    save("rain", [foliage(rng, RATE * 19, True) for _ in range(2)])
    for medium in ("litter", "wade", "snow"):
        for foot in range(2):
            save(f"{medium}{foot}", [step(rng, medium)], loop=False)
    save("crack", [treefall(Random(12031), False)], loop=False, rms=0.024)
    save("impact", [treefall(Random(8507), True)], loop=False, rms=0.034)
