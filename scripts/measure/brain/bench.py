# Compares Claude models as Sosia's brain (SPEC §13 Phase 0 spike 3, docs/plan/08-feel.md): for each model, one
# long-lived `claude -p` like Sosia's, with Sosia's system prompt and canned Sosia-like tools (bench_mcp.py), runs
# a few spoken-style tasks again and again and prints medians and p95s. Each turn has the canned screenshot and
# snapshot attached, as SPEC §13 spike 3 asks. The tools' descriptions are shorter than Sosia's (ToolSchemas), so
# the prompt is a little smaller than the app's: read the numbers as a comparison between models.
#
# It uses the signed-in Claude plan's usage, so it asks for --use-my-plan before it runs anything.
#
#   python3 -I scripts/measure/brain/bench.py --use-my-plan [--runs 10] [--models claude-haiku-5-5:low,...]
#
# Writes raw event streams and the tool log under $MEASURE_OUT (default /tmp/sosia-bench). Like drive.py, the CLI
# gets an environment allowlist only, so no API key or parent-session variables reach it.
import argparse, json, math, os, queue, subprocess, sys, threading, time

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.abspath(os.path.join(HERE, "../../.."))
SYSTEM = os.path.join(REPO, "Sources/Core/Brain/Resources/system.md")
sys.path.insert(0, HERE)
import bench_mcp  # noqa: E402  (the canned screen and snapshot)

TASKS = [
    # (name, what the user says)
    ("chat", "What's a good name for a goldfish? Just one."),
    ("look", "What's the subject of the email that's open?"),
    ("act", "Reply to this email saying I'd love to."),
]

DEFAULT_MODELS = "claude-opus-5-5:low,claude-sonnet-5-5:low,claude-haiku-5-5:low"


def percentile(values, fraction):
    if not values:
        return None
    ordered = sorted(values)
    return ordered[max(1, math.ceil(fraction * len(ordered))) - 1]


class Claude:
    """One `claude -p` process, spoken to in stream-json, as Sosia does."""

    def __init__(self, model, effort, out):
        self.out = out
        os.makedirs(f"{out}/cwd", exist_ok=True)
        with open(f"{out}/mcp.json", "w") as handle:
            json.dump({"mcpServers": {"sosia": {"type": "stdio", "command": "/usr/bin/python3",
                                                "args": ["-I", f"{HERE}/bench_mcp.py", f"{out}/tools.log"]}}}, handle)
        env = {k: os.environ[k] for k in ("HOME", "USER", "LOGNAME", "SHELL", "TMPDIR", "LANG") if k in os.environ}
        env["PATH"] = os.path.expanduser("~/.local/bin") + ":/usr/bin:/bin:/usr/sbin:/sbin"
        args = ["claude", "-p", "--model", model, "--input-format", "stream-json", "--output-format", "stream-json",
                "--verbose", "--include-partial-messages", "--tools", "", "--restricted",
                "--strict-mcp-config", "--mcp-config", f"{out}/mcp.json", "--allowedTools", "mcp__sosia__*",
                "--permission-mode", "dontAsk", "--permission-prompts", "none", "--setting-sources", "",
                "--system-prompt-file", SYSTEM, "--disable-slash-commands", "--no-session-persistence",
                "--max-turns", "20"]
        if effort != "-":
            args += ["--effort", effort]
        self.raw = open(f"{out}/raw.jsonl", "a")
        self.process = subprocess.Popen(args, cwd=f"{out}/cwd", env=env, stdin=subprocess.PIPE,
                                        stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True, bufsize=1)
        self.lines = queue.Queue()
        threading.Thread(target=self._read, daemon=True).start()
        self.send({"type": "control_request", "request_id": "init", "request": {"subtype": "initialize"}})
        for event in self.events(60):
            if event[1].get("type") == "control_response":
                break

    def _read(self):
        for line in self.process.stdout:
            self.lines.put((time.monotonic(), line))
        self.lines.put((time.monotonic(), None))

    def send(self, frame):
        self.process.stdin.write(json.dumps(frame) + "\n")
        self.process.stdin.flush()

    def events(self, timeout):
        end = time.monotonic() + timeout
        while True:
            try:
                at, line = self.lines.get(timeout=max(0.1, end - time.monotonic()))
            except queue.Empty:
                raise TimeoutError("no answer in time")
            if line is None:
                raise RuntimeError("claude exited")
            self.raw.write(line)
            try:
                yield at, json.loads(line)
            except ValueError:
                continue

    def turn(self, text):
        """Times one turn: first word, first tool, first acting tool, done (ms from sending)."""
        start = time.monotonic()
        content = [
            {"type": "image", "source": {"type": "base64", "media_type": "image/png", "data": bench_mcp.SCREEN}},
            {"type": "text", "text": "The front window's controls:\n" + bench_mcp.SNAPSHOT},
            {"type": "text", "text": text},
        ]
        self.send({"type": "user", "message": {"role": "user", "content": content}, "parent_tool_use_id": None,
                   "session_id": "default"})
        times = {"word": None, "tool": None, "act": None, "done": None}
        tools = 0
        for at, event in self.events(180):
            ms = round((at - start) * 1000)
            kind = event.get("type")
            if kind == "stream_event":
                inner = event.get("event", {})
                if inner.get("type") == "content_block_delta" and inner.get("delta", {}).get("type") == "text_delta":
                    times["word"] = times["word"] or ms
                block = inner.get("content_block", {})
                if inner.get("type") == "content_block_start" and block.get("type") == "tool_use":
                    tools += 1
                    times["tool"] = times["tool"] or ms
                    if not block.get("name", "").endswith(("ui_snapshot", "screenshot")):
                        times["act"] = times["act"] or ms
            elif kind == "result":
                times["done"] = ms
                return times, tools, bool(event.get("is_error"))

    def close(self):
        try:
            self.process.stdin.close()
            self.process.wait(timeout=10)
        except (OSError, subprocess.TimeoutExpired):
            self.process.kill()


def main():
    parser = argparse.ArgumentParser(description="Compare Claude models as Sosia's brain.")
    parser.add_argument("--use-my-plan", action="store_true", help="agree to spend the signed-in plan's usage")
    parser.add_argument("--runs", type=int, default=10)
    parser.add_argument("--models", default=DEFAULT_MODELS, help="model:effort pairs, effort - for none")
    args = parser.parse_args()
    if not args.use_my_plan:
        sys.exit("This spends your Claude plan's usage (about %d turns). Run again with --use-my-plan to go ahead."
                 % (args.runs * len(TASKS) * len(args.models.split(","))))

    out_root = os.environ.get("MEASURE_OUT", "/tmp/sosia-bench")
    results = {}
    for pair in args.models.split(","):
        model, _, effort = pair.partition(":")
        effort = effort or "-"
        print(f"\n{model} (effort {effort})", flush=True)
        claude = Claude(model, effort, os.path.join(out_root, f"{model}-{effort}"))
        rows = results.setdefault(pair, {})
        try:
            for run in range(args.runs):
                for name, text in TASKS:
                    times, tools, failed = claude.turn(text)
                    rows.setdefault(name, []).append((times, tools, failed))
                    print(f"  run {run + 1} {name}: {times} tools {tools}{' FAILED' if failed else ''}", flush=True)
                # A fresh conversation each run, as each wake is.
                if run + 1 < args.runs:
                    claude.close()
                    claude = Claude(model, effort, os.path.join(out_root, f"{model}-{effort}"))
        finally:
            claude.close()

    print("\nms from sending the turn: median / p95 (n)")
    for pair, rows in results.items():
        print(f"\n{pair}")
        for name, runs in rows.items():
            parts = []
            for stage in ("word", "tool", "act", "done"):
                values = [times[stage] for times, _, _ in runs if times[stage] is not None]
                if values:
                    parts.append(f"{stage} {percentile(values, 0.5)} / {percentile(values, 0.95)} ({len(values)})")
            steps = [tools for _, tools, _ in runs]
            failed = sum(1 for _, _, bad in runs if bad)
            print(f"  {name:<5} " + "; ".join(parts) + f"; tools median {percentile(steps, 0.5)}; failed {failed}")


if __name__ == "__main__":
    main()
