# Benchmark: how fast can a card made for the question be on screen? (docs/research/widgets.md)
# Runs `claude -p` with Sosia's flags, system prompt and tools, as bench_notes.py does. Each way asks for the card in
# another form:
#   lines   Sosia's own short lines, drawn natively as each arrives
#   json    a flat list of components, as A2UI and its like use
#   html    a small web page
#   live    a tag that names what is wanted; Sosia would fetch it and draw it itself
#   tool    a tool that fetches; Sosia would draw the card from its answer, and the model then says a few words
#   real    what Sosia ships: its own instructions, nothing added, live and written questions
#   trip    the same, for directions and departures (plan 58)
#   own     the same, for timers, lists, this Mac, the calendar and flights (plan 59)
#   fares   the same, for flight prices (plan 60). bench_fares.py times the search itself
#   web     the model searches the web itself, then writes the lines
#
# It uses the signed-in Claude plan's usage, so it asks for --use-my-plan before it runs anything.
#
#   python3 -I scripts/measure/brain/bench_widgets.py --use-my-plan [--runs 2] [--ways lines-opus,...]
#   python3 -I scripts/measure/brain/bench_widgets.py --report <widgets.jsonl>
import argparse, json, os, re, subprocess, sys, threading, time, uuid

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import bench2, bench_notes  # noqa: E402
import bench2_world as world_mod  # noqa: E402

WEATHER = ("London now: 12 C, overcast, feels like 9, wind 19 km/h, rain chance 40%. Hours: 9am 7, 12pm 10, 3pm 12, "
           "6pm 11, 9pm 9. Days: Thu 13/10 drizzle, Fri 14/12 cloudy, Sat 12/6 rain, Sun 8/5 sunny.")
MADE = [
    f"What's the weather in London? Use this, it was just fetched: {WEATHER}",
    "Show me the five tallest buildings in the world, compared.",
    "Compare Swift and Rust for me, side by side.",
    "Show me a plan for a two hour study session with breaks.",
    "What's a good running pace for a 25 minute 5k, with the splits?",
]
FETCHED = ["What's the weather in London?", "Will it rain in Paris this weekend?", "How much is 250 pounds in euros?",
           "What time is it in Tokyo?", "What's the weather like in New York right now?"]
TRIPS = ["How do I get from King's Cross to Tower Bridge on the tube?", "When's the next bus from Oxford Circus?",
         "How long is the drive from Times Square to JFK?", "How do I get to the Louvre from Gare du Nord?",
         "What's the weather like here?", "What's the quickest way from here to Tower Bridge?",
         "How do I get to the British Museum?", "Give me directions by train from London to York today.",
         "I need to be at Heathrow by 5 this afternoon, how do I get there from King's Cross?"]
OWN = ["Set a timer for nine minutes for the pasta.", "Make me a packing list for two nights in Paris.",
       "What's on in my calendar tomorrow?", "How's my Mac doing?", "Is BA117 on time?", "Give the pasta five more minutes.",
       "Cancel the pasta timer."]
FARES = ["Find me flights from London to New York from the 10th to the 17th of February.",
         "How much is a one way flight from Berlin to Lisbon on the 6th of March?",
         "What would it cost to fly from Chicago to Denver some time in April?"]

ASK = "For this turn, show the answer as a card on the screen, written in your reply. Say nothing else. "
LINES = ASK + """Write <card> then short lines, then </card>. Each line is one part, and Sosia draws it as it arrives:
# Title
! 12° | Overcast, feels like 9° | cloud        a big figure, its words, an icon (sun, cloud, rain, snow, clock, money, chart, run, star)
= Wind | 19 km/h        a fact; several in a row sit side by side
~ line | 9am 7 | 12pm 10        a chart: line or bars
| Name | Swift | Rust        a table row; the first is the heading
- an item, or - 0:25 | an item        a list, or a timeline
Use only what helps, at most 14 lines."""
JSON = ASK + """Write <card>, then a JSON array of components, then </card>. Components, each with an id, and children by id:
{"id":"root","component":"Column","children":["a","b"]}, {"id":"a","component":"Text","text":"London","style":"title"},
{"id":"b","component":"Figure","value":"12°","caption":"Overcast","icon":"cloud"}, {"id":"c","component":"Row","children":[]},
{"id":"d","component":"Fact","label":"Wind","value":"19 km/h"},
{"id":"e","component":"Chart","kind":"line","points":[{"label":"9am","value":7}]},
{"id":"f","component":"Table","columns":["Name"],"rows":[["Swift"]]}, {"id":"g","component":"List","items":[{"time":"0:25","text":"Read"}]}
Use only what helps."""
HTML = ASK + """Write <card>, then the card as HTML with a style element and inline SVG for charts and icons, then </card>. No
scripts, no outside files. It is 360 px wide, dark (#13151C) with light text and one blue accent (#8FB8FF), in the system font."""
LIVE = ("Sosia can show live cards: it fetches the facts and draws them itself. When the user asks for one, write only the tag "
        "in your reply, and nothing else: <card weather=\"London\"/>, <card weather=\"Paris\" days=\"Sat,Sun\"/>, "
        "<card money=\"250 GBP EUR\"/> or <card time=\"Tokyo\"/>.")
TOOL = ("When the user asks for weather, exchange rates or the time somewhere, call look_up once. Sosia shows its answer as a "
        "card by itself, so then say the answer in under twelve words.")
WEB = LINES + " Look the facts up with WebSearch first."
LOOK_UP = {"name": "look_up", "description": "Fetches live facts and shows them to the user as a card.", "inputSchema": {
    "type": "object", "properties": {"kind": {"type": "string", "enum": ["weather", "money", "time"]},
                                     "query": {"type": "string", "description": "London, 250 GBP EUR, or Tokyo"}},
    "required": ["kind", "query"]}}

OPUS, SONNET, HAIKU = "claude-opus-5-6", "claude-sonnet-5-6", "claude-haiku-5-5"
FORMS = {"lines": (LINES, MADE), "json": (JSON, MADE), "html": (HTML, MADE), "live": (LIVE, FETCHED),
         "tool": (TOOL, FETCHED), "real": ("", FETCHED + MADE[1:]), "trip": ("", TRIPS), "own": ("", OWN), "fares": ("", FARES),
         "web": (WEB, FETCHED[:2])}
MODELS = {"opus": OPUS, "sonnet": SONNET, "haiku": HAIKU}
WAYS = [f"{form}-{model}" for form in FORMS for model in MODELS]


class World(world_mod.World):
    def call(self, name, args):
        if name != "look_up":
            return super().call(name, args)
        kind = args.get("kind")
        return {"weather": WEATHER, "money": "250 GBP = 291.40 EUR, today's rate 1.1656",
                "time": "Tokyo: Thursday 07:45"}.get(kind, "unknown"), False


def first_part(form, body):
    """Whether the first thing worth showing has come: a whole line, component or element."""
    if form in ("lines", "web", "real", "own", "fares"):
        return bool(re.search(r"^\s*[#!=~|-].*\n", body, re.M))
    if form == "json":
        return bool(re.search(r'\{[^{}]*"component"\s*:\s*"(?!Column|Row)[^{}]*\}', body))
    # A page can't be drawn before its styles are in.
    after = body.split("</style>", 1)
    return len(after) == 2 and bool(re.search(r">\s*[^<\s][^<]*</", after[1]))


def ask(claude, form, words, extra):
    claude.world = World("Mail")
    note = claude.note("Mail") + ("\n" + extra if extra else "")
    with claude.mcp_lock:
        calls = len(claude.mcp)
    sent = claude.send({
        "type": "user", "uuid": str(uuid.uuid4()), "session_id": "default", "parent_tool_use_id": None,
        "client_composed": True, "message": {"role": "user", "content": f"[{note}]\n\n{words}"}})
    ms = lambda at: round((at - sent) * 1000)
    row = {"first_event": None, "opened": None, "first": None, "complete": None, "tokens": 0, "text": "", "tools": []}
    for at, event in claude.events(180):
        if event.get("type") == "result":
            row["done"] = ms(at)
            break
        if event.get("type") != "stream_event":
            continue
        inner = event["event"]
        if inner["type"] == "message_start" and row["first_event"] is None:
            row["first_event"] = ms(at)
        elif inner["type"] == "message_delta":
            row["tokens"] += inner.get("usage", {}).get("output_tokens", 0)
        elif inner["type"] == "content_block_start" and inner["content_block"]["type"] == "tool_use":
            row["tools"].append([inner["content_block"].get("name", ""), ms(at)])
        elif inner["type"] == "content_block_delta" and inner["delta"].get("type") == "text_delta":
            row["text"] += inner["delta"]["text"]
            text = row["text"]
            if form == "tool":
                row["first"] = row["first"] or ms(at)
                continue
            if row["opened"] is None and "<card" in text:
                row["opened"] = ms(at)
            if form == "live" or (form in ("real", "trip", "own", "fares") and re.search(r"<card\s", text)):
                if row["complete"] is None and re.search(r"<card\s[^>]*>", text):
                    row["first"] = row["complete"] = ms(at)
            elif "<card>" in text:
                body = text.split("<card>", 1)[1]
                if row["first"] is None and first_part(form, body):
                    row["first"] = ms(at)
                if row["complete"] is None and "</card>" in body:
                    row["complete"] = ms(at)
    if form == "tool":
        with claude.mcp_lock:
            mine = [c for c in claude.mcp[calls:] if c["name"] == "look_up"]
        # The card can be asked for when the call arrives.
        row["said"], row["first"] = row["first"], None
        if mine:
            row["first"] = row["complete"] = ms(mine[0]["arrived"])
            row["query"] = mine[0]["args"]
    return row


def process(way, run, out, results, lock):
    form, name = way.split("-")
    extra, questions = FORMS[form]
    tools = list(bench2.TOOLS) + ([LOOK_UP] if form == "tool" else [])
    claude = None
    try:
        with bench_notes.start_lock:
            bench2.MODEL = MODELS[name]
            start = subprocess.Popen
            if form == "web":
                def with_web(args, **named):
                    args = list(args)
                    args[args.index("--tools") + 1] = "WebSearch"
                    args[args.index("--allowedTools") + 1] = "mcp__sosia__*,WebSearch"
                    return start(args, **named)
                bench2.subprocess.Popen = with_web
            try:
                claude = bench2.Claude("V5", out, f"{way}-{run}", tools=tools)
            finally:
                bench2.subprocess.Popen = start
        ask(claude, "warm", "Say hello.", "")
        for index in range(len(questions)):
            at = (index + run) % len(questions)
            row = ask(claude, form, questions[at], extra)
            with lock:
                results.write(json.dumps({"way": way, "run": run, "question": at, **row}, ensure_ascii=False) + "\n")
                results.flush()
    except (TimeoutError, RuntimeError) as error:
        print(f"{way} run {run}: {error}", file=sys.stderr)
    finally:
        if claude:
            claude.close()


def report(path):
    rows = [json.loads(line) for line in open(path)]
    p = bench2.pct
    print(f"{'ms, median (p90)':<15}{'n':>4}{'first event':>16}{'first part':>16}{'complete':>17}{'tokens':>8}{'chars':>7}")
    for way in WAYS:
        mine = [r for r in rows if r["way"] == way]
        good = [r for r in mine if r["first"] is not None and r["complete"] is not None]
        if way.startswith("real") and good:
            for kind, some in (("live", lambda q: q < len(FETCHED)), ("written", lambda q: q >= len(FETCHED))):
                part = [r for r in good if some(r["question"])]
                if part:
                    print(f"  {kind:<13}{len(part):>4}  first part {p([r['first'] for r in part], .5)}, "
                          f"complete {p([r['complete'] for r in part], .5)}")
        if not good:
            if mine:
                print(f"{way:<15}   0 of {len(mine)} gave a card")
            continue
        cell = lambda key: f"{p([r[key] for r in good], .5)} ({p([r[key] for r in good], .9)})"
        extra = f"  said {p([r['said'] for r in good if r.get('said')] or [0], .5)}" if way.startswith("tool") else ""
        print(f"{way:<15}{len(good):>4}{cell('first_event'):>16}{cell('first'):>16}{cell('complete'):>17}"
              f"{p([r['tokens'] for r in good], .5):>8}{p([len(r['text']) for r in good], .5):>7}{extra}"
              + (f"  ({len(mine) - len(good)} without a card)" if len(good) < len(mine) else ""))


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--use-my-plan", action="store_true")
    parser.add_argument("--runs", type=int, default=2)
    parser.add_argument("--ways", default=",".join(WAYS))
    parser.add_argument("--report")
    args = parser.parse_args()
    if args.report:
        return report(args.report)
    if not args.use_my_plan:
        sys.exit("This uses your Claude plan. Run it again with --use-my-plan.")
    out = os.path.join(os.environ.get("MEASURE_OUT", "/tmp/sosia-bench-widgets"), time.strftime("%H%M%S"))
    os.makedirs(out, exist_ok=True)
    path, lock = os.path.join(out, "widgets.jsonl"), threading.Lock()
    with open(path, "a") as results:
        threads = [threading.Thread(target=process, args=(way, run, out, results, lock))
                   for run in range(args.runs) for way in args.ways.split(",")]
        [t.start() for t in threads]
        [t.join() for t in threads]
    print(path)
    report(path)


if __name__ == "__main__":
    main()
