# Drives one long-lived `claude -p` (stream-json) and times each turn, on the signed-in Claude plan.
# Usage: python3 -I scripts/measure/brain/drive.py <model> <effort|-> <full|short|one|resume>
# Writes the raw event stream, the MCP log and an empty working directory under $MEASURE_OUT (default /tmp/sosia-measure).
# The CLI gets an environment allowlist only, so no API key or parent-session variables reach it.
import subprocess, json, sys, time, threading, queue, os
model, effort, plan = sys.argv[1], sys.argv[2], sys.argv[3]
here = os.path.dirname(os.path.abspath(__file__))
out = os.environ.get("MEASURE_OUT", "/tmp/sosia-measure"); os.makedirs(f"{out}/cwd", exist_ok=True)
env = {k: os.environ[k] for k in ("HOME", "USER", "LOGNAME", "SHELL", "TMPDIR", "LANG") if k in os.environ}
env["PATH"] = os.path.expanduser("~/.local/bin") + ":/usr/bin:/bin:/usr/sbin:/sbin"
args = ["claude", "-p", "--model", model, "--input-format", "stream-json", "--output-format", "stream-json",
        "--verbose", "--include-partial-messages", "--tools", "", "--restricted",
        "--strict-mcp-config", "--mcp-config", f"{out}/mcp.json", "--allowedTools", "mcp__sosia__*",
        "--permission-mode", "dontAsk", "--permission-prompts", "none", "--setting-sources", "",
        "--system-prompt-file", f"{here}/system.txt", "--disable-slash-commands",
        "--no-session-persistence", "--max-turns", "20"]
if effort != "-": args += ["--effort", effort]
json.dump({"mcpServers": {"sosia": {"type": "stdio", "command": "/usr/bin/python3",
           "args": ["-I", f"{here}/mcp_server.py", f"{out}/mcp.log"]}}}, open(f"{out}/mcp.json", "w"))
raw = open(f"{out}/raw-{model}.jsonl", "w")
t0 = time.monotonic()
p = subprocess.Popen(args, cwd=f"{out}/cwd", env=env, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, bufsize=1)
q = queue.Queue()
def reader():
    for line in p.stdout:
        q.put((time.monotonic(), line))
    q.put((time.monotonic(), None))
threading.Thread(target=reader, daemon=True).start()
def ms(t): return f"{(t - t0) * 1000:.0f}"
def send(obj): p.stdin.write(json.dumps(obj) + "\n"); p.stdin.flush()
def events(timeout=120):
    end = time.monotonic() + timeout
    while True:
        try: t, line = q.get(timeout=max(0.1, end - time.monotonic()))
        except queue.Empty: print("  TIMEOUT"); return
        if line is None: print(f"  process ended at {ms(t)} ms; stderr: {p.stderr.read()[:400]!r}"); return
        raw.write(line); raw.flush()
        try: yield t, json.loads(line)
        except Exception: print(f"  non-JSON: {line[:120]!r}")

# 1. initialize handshake, no user frame
start = time.monotonic()
send({"type": "control_request", "request_id": "init", "request": {"subtype": "initialize"}})
for t, e in events(60):
    if e.get("type") == "control_response":
        print(f"initialize answered: {(t - start) * 1000:.0f} ms after spawn")
        break
    if e.get("type") == "system": print(f"  system/{e.get('subtype')} at {ms(t)}")

def turn(text, interrupt_after_first=False):
    print(f"\nTURN: {text!r}")
    s = time.monotonic(); first = None; tools = []; words = []
    send({"type": "user", "message": {"role": "user", "content": text}, "parent_tool_use_id": None, "session_id": "default"})
    interrupted = None
    for t, e in events(120):
        typ = e.get("type")
        if typ == "system": print(f"  system/{e.get('subtype')} +{(t - s) * 1000:.0f} ms")
        if typ == "stream_event":
            ev = e.get("event", {})
            if ev.get("type") == "content_block_delta" and ev.get("delta", {}).get("type") == "text_delta":
                if first is None:
                    first = t; print(f"  first text delta +{(t - s) * 1000:.0f} ms")
                    if interrupt_after_first:
                        interrupted = time.monotonic()
                        send({"type": "control_request", "request_id": "stop", "request": {"subtype": "interrupt"}})
                words.append(ev["delta"]["text"])
            if ev.get("type") == "content_block_start" and ev.get("content_block", {}).get("type") == "tool_use":
                tools.append(ev["content_block"]["name"]); print(f"  tool_use {ev['content_block']['name']} +{(t - s) * 1000:.0f} ms")
        if typ == "control_response" and interrupted: print(f"  interrupt acknowledged +{(t - interrupted) * 1000:.0f} ms after sending")
        if typ == "user" and isinstance(e.get("message", {}).get("content"), list):
            for b in e["message"]["content"]:
                if b.get("type") == "tool_result": print(f"  tool_result back to model +{(t - s) * 1000:.0f} ms")
        if typ == "result":
            extra = f", {(t - interrupted) * 1000:.0f} ms after interrupt" if interrupted else ""
            u = e.get("usage", {})
            print(f"  result/{e.get('subtype')} +{(t - s) * 1000:.0f} ms{extra}; is_error={e.get('is_error')}; turns={e.get('num_turns')}; in={u.get('input_tokens')} cache_read={u.get('cache_read_input_tokens')} out={u.get('output_tokens')}")
            print(f"  said: {''.join(words)[:160]!r}")
            return

plans = {
  "full": ["Say hello in exactly five words.",
           "Use the get_time tool, then tell me the time in one sentence.",
           "Call the screenshot tool and tell me, in one word, the main colour of the image.",
           "Call get_time three times in a row, then say done.",
           ("Count from one to two hundred in words, one per line.", True)],
  "short": ["Say hello in exactly five words.", "Now say goodbye in exactly five words."],
  "one": ["Say hello in exactly five words."],
  "resume": ["Say hello in exactly five words.", ("Count from one to two hundred in words, one per line.", True), "What was the last thing I asked you? One sentence."],
}
for item in plans[plan]:
    if isinstance(item, tuple): turn(item[0], interrupt_after_first=item[1])
    else: turn(item)
p.stdin.close()
try: p.wait(timeout=10)
except subprocess.TimeoutExpired: p.kill()
print(f"\nexit {p.returncode}")
