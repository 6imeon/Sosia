# Minimal MCP stdio server for the measurement: get_time and screenshot (a solid red PNG).
import sys, json, time, zlib, struct, base64
LOG = open(sys.argv[1], "a") if len(sys.argv) > 1 else None
def log(m):
    if LOG: LOG.write(f"{time.time():.3f} {m}\n"); LOG.flush()
def png(w, h, rgb):
    raw = b"".join(b"\x00" + bytes(rgb) * w for _ in range(h))
    def chunk(t, d): return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d) & 0xffffffff)
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(raw)) + chunk(b"IEND", b"")
TOOLS = [
  {"name": "get_time", "description": "Returns the current time.", "inputSchema": {"type": "object", "properties": {}}},
  {"name": "screenshot", "description": "Returns a screenshot of the screen as an image.", "inputSchema": {"type": "object", "properties": {}}},
]
def reply(i, result): sys.stdout.write(json.dumps({"jsonrpc": "2.0", "id": i, "result": result}) + "\n"); sys.stdout.flush()
for line in sys.stdin:
    try: msg = json.loads(line)
    except Exception: continue
    m, i = msg.get("method"), msg.get("id")
    log(f"recv {m}")
    if i is None: continue
    if m == "initialize":
        reply(i, {"protocolVersion": msg["params"].get("protocolVersion", "2025-06-18"), "capabilities": {"tools": {}}, "serverInfo": {"name": "sosia", "version": "0.0.1"}})
    elif m == "tools/list": reply(i, {"tools": TOOLS})
    elif m == "tools/call":
        name = msg["params"]["name"]; log(f"call {name}")
        if name == "get_time": reply(i, {"content": [{"type": "text", "text": time.strftime("%H:%M:%S")}]})
        elif name == "screenshot": reply(i, {"content": [{"type": "image", "data": base64.b64encode(png(64, 64, (220, 20, 20))).decode(), "mimeType": "image/png"}]})
        else: sys.stdout.write(json.dumps({"jsonrpc": "2.0", "id": i, "error": {"code": -32602, "message": "unknown tool"}}) + "\n"); sys.stdout.flush()
    else: reply(i, {})
