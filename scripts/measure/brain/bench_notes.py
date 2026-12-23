# Benchmark: how long until a note's first words can be on screen (plan 54, docs/research/writing-notes.md).
# Runs `claude -p` with Sosia's flags, its real system prompt and its real tools, as bench2.py does, and asks for
# notes. From one stream it reads both clocks: when a note can show today (its call is complete) and when its first
# word could show (the words are read as they arrive). Variants (see WAYS) change one thing each; every round runs
# all of them at once, so they meet the same network and server.
#
# "now" is Sosia as the working copy has it: the prompt asks for the tag, and a note may come either way. The other
# ways are the experiments that led there; they use the prompt and note tool from before (BEFORE).
#
# It uses the signed-in Claude plan's usage, so it asks for --use-my-plan before it runs anything.
#
#   python3 -I scripts/measure/brain/bench_notes.py --use-my-plan [--runs 3] [--ways now,now-sonnet,...]
#   python3 -I scripts/measure/brain/bench_notes.py --report <notes.jsonl>
#
# Results go under $MEASURE_OUT (default /tmp/sosia-bench-notes): times and the canned questions' notes only.
import argparse, copy, json, os, re, subprocess, sys, threading, time, uuid

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import bench2  # noqa: E402
import bench2_world as world_mod  # noqa: E402

QUESTIONS = [
    "Put up a note with three tips for making a paper plane fly further.",
    "Show me a short plan for clearing my inbox, as a note.",
    "Put a note next to the Reply button saying what it does.",
    "Make a note of the pros and cons of working from home, in short bullets.",
    "Put up a note with a five step stretch routine before a run.",
]
TEXT_FIRST = "Give text before every other field, except id or rect, which come before it. "
OPUS, SONNET, HAIKU = "claude-opus-5-5", "claude-sonnet-5-5", "claude-haiku-5-5"
SCREEN_REPLY = ("Replies are shown on screen, not spoken. For this turn answer in plain words, with no tool: Sosia "
                "puts your words in a note as you write them.")

TAGGED = ("To put a note on the screen, don't call a tool: write it in your reply as <note>its words</note>, or "
          "<note at=\"e14\">its words</note> to put it beside that control. Sosia shows it as you write it. Words "
          "outside the tag are spoken: write none when the note says it all.")
TAG = "tag"
# The tag beside the tool: the tool is still there for colours, fonts and sizes.
BOTH = "both"
BOTH_WORDS = (TAGGED.replace("don't call a tool: write it", "write it")
              + " Use the note tool only when the user asks for a colour, font or size.")

# Sosia as it is: the note is the tag or the tool, whichever the model picks.
NOW = "now"
BEFORE = "ae76908"

# name: (what changes, model, extra environment, text first, reply in words: False, True or TAG)
FINE = {"CLAUDE_CODE_ENABLE_FINE_GRAINED_TOOL_STREAMING": "1"}
WAYS = {
    "now": ("Sosia as it is", OPUS, {}, False, NOW),
    "now-sonnet": ("Sosia as it is, on Sonnet 5.5", SONNET, {}, False, NOW),
    "now-haiku": ("Sosia as it is, on Haiku 5.5", HAIKU, {}, False, NOW),
    "shipped": ("Sosia before plan 54", OPUS, {}, False, False),
    "quiet": ("with the traffic switch plan 43 removed: the CLI asks for no early words", OPUS,
              {"CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC": "1"}, False, False),
    "fine": ("the CLI's fine-grained tool streaming switch", OPUS, FINE, False, False),
    "fine-first": ("the switch, and the note tool asks for its words first", OPUS, FINE, True, False),
    "words": ("the note's words come as the reply, not in a tool call", OPUS, {}, False, True),
    "tag": ("the note is a <note> tag in the reply, and there is no note tool", OPUS, FINE, False, TAG),
    "both": ("the tag, with the note tool kept for colours, fonts and sizes", OPUS, FINE, False, BOTH),
    "sonnet": ("Sonnet 5.5, with the switch", SONNET, FINE, False, False),
    "sonnet-tag": ("Sonnet 5.5, with the tag", SONNET, FINE, False, TAG),
    "haiku": ("Haiku 5.5, with the switch", HAIKU, FINE, False, False),
    "haiku-tag": ("Haiku 5.5, with the tag", HAIKU, FINE, False, TAG),
}
TEXT = re.compile(r'"text"\s*:\s*"((?:[^"\\]|\\.)*)("?)')


def before(path):
    return subprocess.run(["git", "-C", bench2.REPO, "show", f"{BEFORE}:{path}"], capture_output=True, text=True,
                          check=True).stdout


def tools(text_first, in_words):
    chosen = copy.deepcopy(bench2.TOOLS)
    if in_words != NOW:
        old = re.search(r'name: "note",\s*description:\s*"((?:[^"\\]|\\.)*)"',
                        before("Sources/SosiaApp/Tools/ToolSchemas.swift"))[1]
        for tool in chosen:
            if tool["name"] == "note":
                tool["description"] = json.loads(f'"{old}"')
    if in_words == TAG:
        chosen = [tool for tool in chosen if tool["name"] != "note"]
    if text_first:
        for tool in chosen:
            if tool["name"] == "note":
                tool["description"] = TEXT_FIRST + tool["description"]
                fields = tool["inputSchema"]["properties"]
                order = ["id", "rect", "text"] + [f for f in fields if f not in ("id", "rect", "text")]
                tool["inputSchema"]["properties"] = {f: fields[f] for f in order}
    return chosen


def whole_word(text, closed):
    return bool(re.search(r"\w\S*\s", text)) or (closed and bool(text.strip()))


def ask(claude, words, reply_in_words):
    """One turn. Times in ms from sending the question."""
    claude.world = world_mod.World("Mail")
    extra = {TAG: TAGGED, BOTH: BOTH_WORDS, NOW: None, False: None}.get(reply_in_words, SCREEN_REPLY)
    note = claude.note("Mail") + ("\n" + extra if extra else "")
    sent = claude.send({
        "type": "user", "uuid": str(uuid.uuid4()), "session_id": "default", "parent_tool_use_id": None,
        "client_composed": True, "message": {"role": "user", "content": f"[{note}]\n\n{words}"}})
    ms = lambda at: round((at - sent) * 1000)
    record = {"first_event": None, "thought": 0, "begin": None, "word": None, "complete": None, "fields": None,
              "text": "", "pieces": [], "other_tools": [], "said": ""}
    by_tool, by_words = reply_in_words in (False, NOW), bool(reply_in_words)
    kind, thinking, js = None, None, ""
    for at, event in claude.events(120):
        if event.get("type") == "result":
            record["done"] = ms(at)
            break
        if event.get("type") != "stream_event":
            continue
        inner = event["event"]
        step = inner.get("type")
        if step == "message_start" and record["first_event"] is None:
            record["first_event"] = ms(at)
        if record["complete"] is not None:
            continue
        if step == "content_block_start":
            block = inner["content_block"]
            kind = block["type"]
            if kind == "thinking":
                thinking = at
            name = (block.get("name") or "").replace("mcp__sosia__", "")
            if kind == "tool_use" and name != "note":
                record["other_tools"].append(name)
                kind = "other"
            if (kind == "tool_use" and by_tool) or (kind == "text" and by_words):
                record["begin"], js = ms(at), ""
        elif step == "content_block_delta":
            delta = inner["delta"]
            if kind == "tool_use" and delta.get("type") == "input_json_delta":
                js += delta["partial_json"]
                found = TEXT.search(js)
                if found:
                    text = json.loads('"' + re.sub(r"\\u[0-9a-fA-F]{0,3}$", "", found[1]) + '"', strict=False)
                    if record["fields"] is None:
                        record["fields"] = js[:found.start()]
                    new = text[len(record["text"]):]
                    if new:
                        record["pieces"].append([ms(at), new])
                    record["text"] = text
                    if record["word"] is None and whole_word(text, bool(found[2])):
                        record["word"] = ms(at)
            elif kind == "text" and by_words and delta.get("type") == "text_delta":
                js += delta["text"]
                words, closed = js, False
                if reply_in_words in (TAG, BOTH, NOW):
                    tag = re.search(r"<note( [^>]*)?>(.*?)(</note>|$)", js, re.S)
                    record["said"] = re.sub(r"<note.*?(</note>|$)", "", js, flags=re.S).strip()
                    if not tag:
                        continue
                    record["at"] = tag[1] if tag[1] and "at=" in tag[1] else None
                    record["tag"] = True
                    words, closed = tag[2], bool(tag[3])
                    words = re.sub(r"</?n?o?t?e?$", "", words)
                new = words[len(record["text"]):]
                if new:
                    record["pieces"].append([ms(at), new])
                record["text"] = words
                if record["word"] is None and whole_word(words, closed):
                    record["word"] = ms(at)
        elif step == "content_block_stop":
            if kind == "thinking" and thinking:
                record["thought"] += round((at - thinking) * 1000)
            # With both on offer, words with no note in them aren't the note.
            noted = kind == "tool_use" or (kind == "text" and by_words and (reply_in_words != NOW or record["text"]))
            if record["begin"] is not None and noted:
                record["complete"] = ms(at)
            kind = None
    return record


def process(way, run, out, results, lock):
    _, model, extra, text_first, in_words = WAYS[way]
    # As Sosia ships since plan 33: the front window in the turn note, and turns may end silently.
    variant = f"notes-{way}"
    bench2.VARIANTS[variant] = ("", {**bench2.VARIANTS["V5"][1], **extra}, True, False, False)
    system = None
    if in_words != NOW:
        system = os.path.join(out, "system-before.md")
        with start_lock:
            with open(system, "w") as file:
                file.write(before("Sources/Brain/Resources/system.md"))
    claude = Model(model, variant, out, f"{way}-{run}", system=system, tools=tools(text_first, in_words))
    try:
        ask(claude, "Say hello.", False)
        for index in range(len(QUESTIONS)):
            at = (index + run) % len(QUESTIONS)
            record = ask(claude, QUESTIONS[at], in_words)
            with lock:
                results.write(json.dumps({"way": way, "run": run, "question": at, **record}, ensure_ascii=False) + "\n")
                results.flush()
    except (TimeoutError, RuntimeError) as error:
        print(f"{way} run {run}: {error}", file=sys.stderr)
    finally:
        claude.close()


start_lock = threading.Lock()


def environment(extra):
    """What ClaudeCli.environment gives the CLI today, and nothing else. bench2's own is as it was for plan 33."""
    env = {k: os.environ[k] for k in ("HOME", "USER", "LOGNAME", "SHELL", "TMPDIR", "LANG") if k in os.environ}
    env["PATH"] = os.path.expanduser("~/.local/bin") + ":/usr/bin:/bin:/usr/sbin:/sbin"
    env.update({k: "1" for k in ("DISABLE_AUTOUPDATER", "DISABLE_ERROR_REPORTING", "DISABLE_BUG_COMMAND")})
    env.update(extra)
    if any(k.startswith("ANTHROPIC") for k in env):
        sys.exit("refusing to run: an ANTHROPIC_* variable would reach the CLI")
    return env


bench2.environment = environment


def Model(model, *args, **named):
    """A bench2.Claude on `model`: bench2 reads the model from a global when it starts the process."""
    with start_lock:
        bench2.MODEL = model
        return bench2.Claude(*args, **named)


def report(path):
    rows = [json.loads(line) for line in open(path)]
    p = bench2.pct
    print(f"{'ms, median (p90)':<13}{'n':>4}{'first event':>16}{'note begins':>16}{'complete (today)':>19}"
          f"{'first word':>16}{'begin→word':>13}{'begin→complete':>17}{'gain on writing':>17}{'chars':>7}")
    for way in WAYS:
        mine = [r for r in rows if r["way"] == way and r["word"] is not None and r["complete"] is not None]
        missed = sum(1 for r in rows if r["way"] == way) - len(mine)
        if not mine:
            continue
        cell = lambda values: f"{p(values, .5)} ({p(values, .9)})"
        wait = [r["word"] - r["begin"] for r in mine]
        whole = [r["complete"] - r["begin"] for r in mine]
        print(f"{way:<13}{len(mine):>4}{cell([r['first_event'] for r in mine]):>16}{cell([r['begin'] for r in mine]):>16}"
              f"{cell([r['complete'] for r in mine]):>19}{cell([r['word'] for r in mine]):>16}{cell(wait):>13}"
              f"{cell(whole):>17}{p(whole, .5) / max(1, p(wait, .5)):>16.1f}x{p([len(r['text']) for r in mine], .5):>7}"
              + (f"  ({missed} without a note)" if missed else ""))
    for way in WAYS:
        tagged = [r for r in rows if r["way"] == way and WAYS[way][4] in (TAG, BOTH, NOW)]
        if tagged:
            beside = [r for r in tagged if r["question"] == 2]
            print(f"  {way}: {sum(1 for r in tagged if r.get('tag'))} of {len(tagged)} used the tag; "
                  f"{sum(1 for r in beside if r.get('at'))} of {len(beside)} named the control when asked to; "
                  f"{sum(1 for r in tagged if r.get('said'))} said something too; "
                  f"{sum(1 for r in tagged if r['text'].lstrip().startswith('# '))} opened with a title; "
                  f"{sum(1 for r in tagged if r.get('other_tools'))} used another tool first")
    for way in WAYS:
        fields = {}
        for r in rows:
            if r["way"] == way and r["fields"] is not None:
                names = ", ".join(re.findall(r'"(\w+)"\s*:', r["fields"])) or "nothing"
                fields[names] = fields.get(names, 0) + 1
        if fields:
            print(f"  {way}: written before the words: {fields}")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--use-my-plan", action="store_true")
    parser.add_argument("--runs", type=int, default=3)
    parser.add_argument("--ways", default=",".join(WAYS))
    parser.add_argument("--report")
    args = parser.parse_args()
    if args.report:
        return report(args.report)
    if not args.use_my_plan:
        sys.exit("This uses your Claude plan. Run it again with --use-my-plan.")
    out = os.path.join(os.environ.get("MEASURE_OUT", "/tmp/sosia-bench-notes"), time.strftime("%H%M%S"))
    os.makedirs(out, exist_ok=True)
    path, lock = os.path.join(out, "notes.jsonl"), threading.Lock()
    with open(path, "a") as results:
        # Two rounds at a time: quick enough to use often, and every way still meets the same conditions.
        for first in range(0, args.runs, 2):
            threads = [threading.Thread(target=process, args=(way, run, out, results, lock))
                       for run in range(first, min(first + 2, args.runs)) for way in args.ways.split(",")]
            [t.start() for t in threads]
            [t.join() for t in threads]
    print(path)
    report(path)


if __name__ == "__main__":
    main()
