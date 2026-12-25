# Benchmark: how long does the owner's model take to find flight prices, and what does it find? (plan 60)
# Runs `claude -p` as Sosia's fares session does: web search only, low effort, and Sources/Core/Brain/Resources/fares.md.
# The trips are made up.
#
# It uses the signed-in Claude plan's usage, so it asks for --use-my-plan before it runs anything.
#
#   python3 -I scripts/measure/brain/bench_fares.py --use-my-plan [--models opus,sonnet,haiku]
import argparse, json, os, shutil, subprocess, sys, tempfile, threading, time

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))))
PROMPT = os.path.join(ROOT, "Sources/Core/Brain/Resources/fares.md")
MODELS = {"opus": "claude-opus-5-6", "sonnet": "claude-sonnet-5-6", "haiku": "claude-haiku-5-5"}
KEPT = ("HOME", "USER", "LOGNAME", "SHELL", "TMPDIR", "LANG", "PATH")


def trips():
    year = time.localtime().tm_year + 1
    return [f"Flights from London to New York, return, out {year}-02-10, back {year}-02-17.",
            f"Flights from Berlin to Lisbon, one way, on {year}-03-06.",
            f"Flights from Chicago to Denver, in April {year}, on any days."]


def search(cli, name, trip, folder, lock):
    started = time.monotonic()
    child = subprocess.Popen(
        [cli, "-p", "--model", MODELS[name], "--effort", "low", "--output-format", "stream-json", "--verbose",
         "--tools", "WebSearch", "--restricted", "--setting-sources", "", "--settings", '{"disableAllHooks":true}',
         "--strict-mcp-config", "--allowedTools", "WebSearch", "--permission-mode", "dontAsk", "--system-prompt-file",
         PROMPT, "--disable-slash-commands", "--no-session-persistence", "--max-turns", "5"],
        stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True, cwd=folder,
        env={key: os.environ[key] for key in KEPT if key in os.environ})
    child.stdin.write(time.strftime("Today is %Y-%m-%d. ") + trip)
    child.stdin.close()
    searches, answer = 0, ""
    for line in child.stdout:
        event = json.loads(line)
        if event.get("type") == "assistant":
            searches += sum(part["type"] == "tool_use" for part in event["message"]["content"])
        elif event.get("type") == "result":
            answer = event.get("result", "")
    child.wait()
    with lock:
        print(f"{name}, {time.monotonic() - started:.1f} s, {searches} searches. {trip}\n{answer}\n", flush=True)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--use-my-plan", action="store_true")
    parser.add_argument("--models", default="opus,sonnet,haiku")
    args = parser.parse_args()
    if not args.use_my_plan:
        sys.exit("This uses your Claude plan. Run it again with --use-my-plan.")
    cli = shutil.which("claude") or sys.exit("The claude program isn't installed.")
    lock = threading.Lock()
    with tempfile.TemporaryDirectory() as folder:
        threads = [threading.Thread(target=search, args=(cli, name, trip, folder, lock))
                   for name in args.models.split(",") for trip in trips()]
        [t.start() for t in threads]
        [t.join() for t in threads]


if __name__ == "__main__":
    main()
