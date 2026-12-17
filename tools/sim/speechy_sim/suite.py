# Copied unchanged from speechy (the owner's own project): sim/src/speechy_sim/suite.py, for plan 05.
"""Scenario suite schema (spec §11) and loader for `scenarios/suites/<name>.yaml`.

Shared by the sim, which plays a suite's scenarios (`mixer.build_mix` takes
`Scenario.mix_spec()`), and the bot API, which lists and checks suites (`speechy-sim` is
a path dependency of the bot). Every model forbids unknown keys, so a typo in a suite is
an error, not a silently skipped expectation.

A scenario:

- `id`: unique in the suite; also its results folder name.
- `kind`: the spec §11 core-suite row it belongs to. Scoring (3.5) groups by it: the
  pause and filler kinds give the false cut-off rate, backchannel and echo the false
  barge-in rate, barge_in the missed barge-in rate.
- `speech`, `noise`, `echo`: as `mixer.py` documents. Files are relative to the
  scenarios folder's `speech/` and `noise/`.
- `expect`: what passes. `turns` (replies the bot started to the caller), `interruptions`
  (times the caller cut the bot off), `max_interrupt_latency_ms` (caller's speech start
  to the bot's interruption, for each segment played after a `wait_for`),
  `transcript_contains` (phrases the STT must get; `score.normalize` on both sides).
  At least one, unless `record_only`.
- `record_only`: measured and kept, never pass or fail (spec: the two-speaker row).

WER references are the speech files' `<name>.txt` (3.3), joined in order.

Validation context: pass `{"scenarios_dir": Path}` to also check that every file exists
and every speech file has its reference transcript. `load_suite` does.

    python -m speechy_sim.suite [--root /scenarios] [core-v1 ...]   # check, list scenarios
"""

import argparse
import re
import sys
from pathlib import Path, PurePosixPath
from typing import Annotated, Literal

import yaml
from pydantic import (
    AfterValidator,
    BaseModel,
    ConfigDict,
    Field,
    ValidationError,
    ValidationInfo,
    field_validator,
    model_validator,
)

# Also the file name and a folder name in run results, so kept to a safe slug.
NAME_PATTERN = r"^[a-z0-9][a-z0-9_-]{0,63}$"
ID_PATTERN = r"^[a-z0-9][a-z0-9._-]{0,79}$"
SUITES = "suites"

Kind = Literal[
    "clean",  # baseline latency
    "pause",  # mid-sentence pause: false cut-offs
    "filler",  # trailing "um...": incomplete-turn handling
    "backchannel",  # during bot speech: false barge-in
    "barge_in",  # interrupt latency, history truncation
    "echo",  # self-interruption
    "noise",  # VAD false triggers, WER
    "jargon",  # STT vocabulary
    "two_speakers",  # robustness, record only
]


class _Model(BaseModel):
    model_config = ConfigDict(extra="forbid")


def _relative_wav(v: str) -> str:
    p = PurePosixPath(v)
    if p.is_absolute() or ".." in p.parts or p.suffix != ".wav" or "\\" in v:
        raise ValueError("must be a relative .wav path inside the folder, without '..'")
    return v


WavPath = Annotated[str, AfterValidator(_relative_wav)]


class SpeechFile(_Model):
    file: WavPath = Field(description="WAV under speech/")


class Gap(_Model):
    gap: float = Field(ge=0, le=30, description="Seconds of silence")


class Wait(_Model):
    wait_for: Literal["bot_speaking"]
    offset: float = Field(0.0, ge=0, le=30, description="Seconds after the event")


SpeechItem = SpeechFile | Gap | Wait


class Noise(_Model):
    file: WavPath = Field(description="WAV under noise/, looped for the whole call")
    snr_db: float = Field(ge=-10, le=60, description="Speech-active level over noise level")
    seed: int | None = Field(None, ge=0, description="Loop start; default: the run's seed")


class Echo(_Model):
    delay_ms: float = Field(ge=20, le=1000, description="Speaker-to-mic delay (min one frame)")
    gain_db: float = Field(ge=-60, le=0, description="Echo level relative to the bot's audio")


class Expect(_Model):
    turns: int | None = Field(None, ge=0, le=20)
    interruptions: int | None = Field(None, ge=0, le=20)
    max_interrupt_latency_ms: int | None = Field(None, gt=0, le=10_000)
    transcript_contains: list[str] = Field(default_factory=list)

    @field_validator("transcript_contains")
    @classmethod
    def _phrases(cls, v: list[str]) -> list[str]:
        if any(not p.strip() for p in v):
            raise ValueError("phrases must not be blank")
        return v

    @model_validator(mode="after")
    def _latency_needs_an_interruption(self):
        if self.max_interrupt_latency_ms is not None and not self.interruptions:
            raise ValueError("max_interrupt_latency_ms needs interruptions >= 1")
        return self

    @property
    def empty(self) -> bool:
        return self == Expect()


def _check_files(scenario: "Scenario", root: Path) -> None:
    missing = []
    for f in scenario.speech_files:
        wav = root / "speech" / f
        missing += [str(p) for p in (wav, wav.with_suffix(".txt")) if not p.is_file()]
    if scenario.noise and not (root / "noise" / scenario.noise.file).is_file():
        missing.append(str(root / "noise" / scenario.noise.file))
    if missing:
        raise ValueError(f"missing: {', '.join(missing)}")


class Scenario(_Model):
    id: str = Field(pattern=ID_PATTERN)
    kind: Kind
    note: str = Field("", description="What it checks, for people reading results")
    speech: list[SpeechItem] = Field(min_length=1)
    noise: Noise | None = None
    echo: Echo | None = None
    expect: Expect = Field(default_factory=Expect)
    record_only: bool = False

    @field_validator("speech")
    @classmethod
    def _segments(cls, items: list[SpeechItem]) -> list[SpeechItem]:
        # The same rules as mixer.build_segments, checked without reading any audio.
        has_file = False
        for i, item in enumerate(items):
            if isinstance(item, Wait):
                if i == 0:
                    continue  # waits for the bot's greeting
                if not has_file:
                    raise ValueError(f"item {i}: a wait must follow a file")
                has_file = False
            elif isinstance(item, SpeechFile):
                has_file = True
        if not has_file:
            raise ValueError("each part (before, between and after waits) needs a file")
        return items

    @model_validator(mode="after")
    def _scored_or_recorded(self, info: ValidationInfo):
        if self.record_only and not self.expect.empty:
            raise ValueError("record_only scenarios have no expect")
        if not self.record_only and self.expect.empty:
            raise ValueError("expect needs at least one key (or set record_only)")
        if self.kind == "two_speakers" and not self.record_only:
            raise ValueError("two_speakers is record_only (spec §11)")
        if self.expect.max_interrupt_latency_ms is not None and not any(
            isinstance(item, Wait) for item in self.speech
        ):
            raise ValueError("max_interrupt_latency_ms needs a wait_for segment to time from")
        if info.context and (root := info.context.get("scenarios_dir")):
            _check_files(self, Path(root))
        return self

    @property
    def speech_files(self) -> list[str]:
        return [item.file for item in self.speech if isinstance(item, SpeechFile)]

    def mix_spec(self) -> dict:
        """`speech`, `noise` and `echo` as `mixer.build_mix` takes them."""
        return self.model_dump(include={"speech", "noise", "echo"}, exclude_none=True)

    def reference(self, root: str | Path) -> str:
        """The words the caller says: the speech files' reference transcripts, in order."""
        speech = Path(root) / "speech"
        return " ".join(
            (speech / f).with_suffix(".txt").read_text().strip() for f in self.speech_files
        )


class Suite(_Model):
    suite: str = Field(pattern=NAME_PATTERN)
    description: str = ""
    scenarios: list[Scenario] = Field(min_length=1)

    @field_validator("scenarios")
    @classmethod
    def _unique_ids(cls, v: list[Scenario]) -> list[Scenario]:
        seen: set[str] = set()
        dupes = sorted({s.id for s in v if s.id in seen or seen.add(s.id)})
        if dupes:
            raise ValueError(f"duplicate ids: {', '.join(dupes)}")
        return v

    def scenario(self, scenario_id: str) -> Scenario:
        for s in self.scenarios:
            if s.id == scenario_id:
                return s
        raise KeyError(scenario_id)


class SuiteError(Exception):
    """A suite that is missing, unreadable or invalid; the message says which."""


def suite_path(root: str | Path, name: str) -> Path:
    if not re.match(NAME_PATTERN, name):
        raise SuiteError(f"bad suite name {name!r}")
    return Path(root) / SUITES / f"{name}.yaml"


def list_suites(root: str | Path) -> list[str]:
    folder = Path(root) / SUITES
    return sorted(
        p.stem for p in folder.glob("*.yaml") if p.is_file() and re.match(NAME_PATTERN, p.stem)
    )


def load_suite(root: str | Path, name: str) -> Suite:
    """`<root>/suites/<name>.yaml`, validated, with its files checked under `root`."""
    path = suite_path(root, name)
    try:
        raw = yaml.safe_load(path.read_text())
    except FileNotFoundError:
        raise SuiteError(f"no suite {name!r} ({path})") from None
    except (OSError, yaml.YAMLError) as e:
        raise SuiteError(f"{path}: {e}") from None
    try:
        suite = Suite.model_validate(raw, context={"scenarios_dir": Path(root)})
    except ValidationError as e:
        raise SuiteError(f"{path}: {e}") from None
    if suite.suite != name:
        raise SuiteError(f"{path}: `suite: {suite.suite}` doesn't match the file name")
    return suite


def main() -> int:
    ap = argparse.ArgumentParser(description="Check scenario suites and list their scenarios.")
    ap.add_argument("names", nargs="*", help="suite names (default: all)")
    ap.add_argument("--root", default="/scenarios", help="has suites/, speech/ and noise/")
    args = ap.parse_args()
    names = args.names or list_suites(args.root)
    if not names:
        print(f"no suites in {Path(args.root) / SUITES}", file=sys.stderr)
        return 1
    ok = True
    for name in names:
        try:
            suite = load_suite(args.root, name)
        except SuiteError as e:
            print(e, file=sys.stderr)
            ok = False
            continue
        kinds: dict[str, int] = {}
        for s in suite.scenarios:
            kinds[s.kind] = kinds.get(s.kind, 0) + 1
        print(
            f"{name}: {len(suite.scenarios)} scenarios ({', '.join(f'{k} {n}' for k, n in kinds.items())})"
        )
        for s in suite.scenarios:
            expect = "record only" if s.record_only else s.expect.model_dump(exclude_defaults=True)
            print(f"  {s.id}: {expect}")
    return 0 if ok else 1


if __name__ == "__main__":
    raise SystemExit(main())
