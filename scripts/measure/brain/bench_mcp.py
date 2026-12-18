# MCP stdio server for bench.py: Sosia-like tools with canned answers. ui_snapshot returns a fixed Mail window,
# screenshot a 1440x900 PNG, and the acting tools say ok with a fresh snapshot, as Sosia's do. Nothing on the Mac
# is read or touched. Logs each call with its time to the file given as the first argument.
import base64, json, struct, sys, time, zlib

LOG = None


def log(message):
    if LOG:
        LOG.write(f"{time.time():.3f} {message}\n")
        LOG.flush()


def png(width, height):
    """A banded image, so it compresses like a real screen rather than to nothing."""
    rows = []
    for y in range(height):
        shade = (y * 7) % 256
        rows.append(b"\x00" + bytes((shade, 240 - shade // 2, 200)) * width)
    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data) & 0xFFFFFFFF)
    header = struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header) + chunk(b"IDAT", zlib.compress(b"".join(rows))) + chunk(b"IEND", b"")


SCREEN = base64.b64encode(png(1440, 900)).decode()

SNAPSHOT = "\n".join(
    ["app Mail (com.apple.mail) window \"Inbox – 3 messages\" [0,25,1440,875]"]
    + [
        'e1 AXButton "Get Mail" [380,40,32,28]',
        'e2 AXButton "Compose" [420,40,32,28]',
        'e3 AXButton "Reply" [700,40,32,28]',
        'e4 AXButton "Reply All" [740,40,32,28]',
        'e5 AXButton "Forward" [780,40,32,28]',
        'e6 AXButton "Delete" [820,40,32,28] risk',
        'e7 AXTextField "Search" [1180,40,240,28]',
        'e8 AXTable "Messages" [300,80,420,795]',
    ]
    + [f'e{9 + i} AXRow "Message {i + 1}" [300,{80 + i * 60},420,60]' for i in range(3)]
    + ['e12 AXStaticText "Subject: Lunch on Friday?" [740,100,680,24]',
       'e13 AXStaticText =\"Are you free for lunch on Friday at one?\" [740,140,680,400]']
)

TOOLS = [
    {"name": "ui_snapshot", "description": "Lists the front app's controls.",
     "inputSchema": {"type": "object", "properties": {"scope": {"type": "string"}}}},
    {"name": "screenshot", "description": "A picture of the screen.",
     "inputSchema": {"type": "object", "properties": {}}},
    {"name": "ui_act", "description": "Acts on a control by id: press, focus, set_value.",
     "inputSchema": {"type": "object", "properties": {
         "id": {"type": "string"}, "action": {"type": "string"}, "value": {"type": "string"},
         "because": {"type": "string", "enum": ["user", "screen"]}}, "required": ["id", "action"]}},
    {"name": "type", "description": "Types text into the focused field.",
     "inputSchema": {"type": "object", "properties": {"text": {"type": "string"},
                                                       "because": {"type": "string"}}, "required": ["text"]}},
    {"name": "ask_confirm", "description": "Asks the user to press Return before an irreversible step.",
     "inputSchema": {"type": "object", "properties": {"summary": {"type": "string"}, "risk": {"type": "string"}},
                     "required": ["summary"]}},
]


def reply(request_id, result):
    sys.stdout.write(json.dumps({"jsonrpc": "2.0", "id": request_id, "result": result}) + "\n")
    sys.stdout.flush()


def text(words):
    return {"content": [{"type": "text", "text": words}]}


def serve():
    for line in sys.stdin:
        try:
            message = json.loads(line)
        except ValueError:
            continue
        method, request_id = message.get("method"), message.get("id")
        if request_id is None:
            continue
        if method == "initialize":
            reply(request_id, {"protocolVersion": message["params"].get("protocolVersion", "2025-06-18"),
                               "capabilities": {"tools": {}}, "serverInfo": {"name": "sosia", "version": "0.0.1"}})
        elif method == "tools/list":
            reply(request_id, {"tools": TOOLS})
        elif method == "tools/call":
            name = message["params"]["name"]
            log(f"call {name}")
            if name == "ui_snapshot":
                reply(request_id, text(SNAPSHOT))
            elif name == "screenshot":
                reply(request_id, {"content": [{"type": "image", "data": SCREEN, "mimeType": "image/png"}]})
            elif name == "ask_confirm":
                reply(request_id, text("cancelled_by_user: the user pressed Esc; nothing was done"))
            else:
                reply(request_id, text("ok\n" + SNAPSHOT))
        else:
            reply(request_id, {})


if __name__ == "__main__":
    # bench.py imports this file for the screen and snapshot it attaches to each turn: only the server logs.
    LOG = open(sys.argv[1], "a") if len(sys.argv) > 1 else None
    serve()
