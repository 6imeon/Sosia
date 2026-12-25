"""Turns a speechy suite into the JSON plan sosia-sim reads (plan 05; docs/research/talk-loop-harness.md).

Swift has no YAML reader, and the noise loop's start comes from NumPy's generator, so both are done here with
speechy's own suite loader and the same NumPy call as speechy's mixer (`mixer.py`, `NoiseLoop`).

    uv run python prepare.py --root ~/Downloads/speechy/scenarios --suite core-v1 \
        [--profile ~/Downloads/speechy/config/profiles/fast.yaml] [--seed 0] --out plan.json

The plan holds file names, settings and the profile's vocabulary. It stays out of the repo, like the runs.
"""

import argparse
import json
import wave
from pathlib import Path

import numpy as np
import yaml

from speechy_sim.suite import Gap, SpeechFile, Wait, load_suite

CALL_RATE = 48_000


def noise_start(path: Path, seed: int) -> int:
    """The loop's first sample at 48 kHz, as `mixer.py` picks it."""
    with wave.open(str(path)) as w:
        size = round(w.getnframes() * CALL_RATE / w.getframerate())
    return int(np.random.default_rng(seed).integers(size))


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--root", required=True, type=Path)
    parser.add_argument("--suite", default="core-v1")
    parser.add_argument("--profile", type=Path)
    parser.add_argument("--seed", type=int, default=0)
    parser.add_argument("--out", required=True, type=Path)
    args = parser.parse_args()

    root = args.root.expanduser()
    suite = load_suite(root, args.suite)
    vocabulary: list[str] = []
    if args.profile:
        profile = yaml.safe_load(args.profile.expanduser().read_text())
        vocabulary = list((profile.get("stt") or {}).get("vocabulary") or [])

    scenarios = []
    for s in suite.scenarios:
        speech = []
        for item in s.speech:
            if isinstance(item, SpeechFile):
                speech.append({"file": item.file})
            elif isinstance(item, Gap):
                speech.append({"gap": item.gap})
            elif isinstance(item, Wait):
                speech.append({"wait_for": item.wait_for, "offset": item.offset})
        noise = None
        if s.noise:
            seed = s.noise.seed if s.noise.seed is not None else args.seed
            noise = {
                "file": s.noise.file,
                "snr_db": s.noise.snr_db,
                "seed": seed,
                "start": noise_start(root / "noise" / s.noise.file, seed),
            }
        echo = {"delay_ms": s.echo.delay_ms, "gain_db": s.echo.gain_db} if s.echo else None
        scenarios.append(
            {"id": s.id, "kind": s.kind, "record_only": s.record_only, "speech": speech, "noise": noise, "echo": echo}
        )

    plan = {"suite": args.suite, "root": str(root), "vocabulary": vocabulary, "scenarios": scenarios}
    args.out.write_text(json.dumps(plan, indent=1))
    print(f"{len(scenarios)} scenarios, {len(vocabulary)} vocabulary terms -> {args.out}")


if __name__ == "__main__":
    main()
