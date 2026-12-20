# Extracts Sosia's main-session tool list (ToolSchemas.all: names, descriptions, input schemas, each with `doing`)
# from Sources/SosiaApp/Tools/ToolSchemas.swift into tools.json beside this script, for bench2.py. It reads the
# Swift literals with a small parser: enough for the shapes ToolSchemas uses, not Swift in general. Enum cases and
# limits that live in other files are in the tables below, each with its source; update them if those change.
#
# tools.json is a fixture: the tool list as it was for plan 33. Run this again before running bench2.py later.
#
#   python3 -I scripts/measure/brain/extract_tools.py
import json, os, re, sys

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.abspath(os.path.join(HERE, "../../.."))
SOURCE = os.path.join(REPO, "Sources/SosiaApp/Tools/ToolSchemas.swift")

# Enum raw values, in declaration order.
ENUMS = {
    "DrawShape": ["arrow", "circle", "underline", "tick", "cross", "line"],  # ToolSchemas.swift
    "MediaAction": ["play", "pause", "next", "previous", "status"],  # Hands/MediaControl.swift
    "MediaApp": ["spotify", "music"],  # Hands/MediaControl.swift
    "TaskPlan.Change.Kind": ["done", "skip", "rewrite", "remove", "add"],  # SosiaApp/Tools/TaskPlan.swift
    "JobToolAction": ["start", "tell", "update", "done", "stop"],  # SosiaApp/Jobs/JobBoard.swift
    "JobToolState": ["working", "waiting_on_app", "needs_you", "failed"],  # SosiaApp/Jobs/JobBoard.swift
    "JobReportState": ["working", "waiting_on_app", "needs_you", "done", "failed"],  # JobBoard.swift
    "ResearchAction": ["start", "sources"],  # SosiaApp/Learning/Researcher.swift
    "Pace": ["steady", "quick", "fastest"],  # SosiaApp/Tools/Pace.swift
    "ReplyMode": ["spoken", "on_screen"],  # SosiaApp/Talk/ReplyMode.swift
    "BoxColor": ["none", "white", "grey", "yellow", "orange", "red", "pink", "violet", "blue", "cyan", "teal",
                 "green"],  # SosiaApp/Diagram/DiagramBoard.swift
    "BoxShape": ["box", "ellipse", "diamond"],  # SosiaApp/Diagram/DiagramBoard.swift
    "Writing.Size": ["small", "medium", "large"],  # Overlay/Views/Sketch.swift
}
INK = ["blue", "red", "orange", "yellow", "green", "purple", "white", "black"]  # Overlay/Views/Sketch.swift
CONFIRM_RISKS = ["send", "post", "submit", "delete", "agree", "quit", "command", "pay", "install", "settings",
                 "other"]  # SosiaToolHost.confirmRisks
NUMBERS = {
    "Writing.limit": 200,  # Overlay/Views/Sketch.swift
    "NoteRequest.limit": 600,  # Overlay/Views/ScreenNote.swift
    "TaskPlan.itemLimit": 12, "TaskPlan.textLimit": 80,  # SosiaApp/Tools/TaskPlan.swift
    "JobBoard.titleLimit": 60, "JobBoard.stepLimit": 200, "JobBoard.answerLimit": 4,
    "JobBoard.answerLength": 40,  # SosiaApp/Jobs/JobBoard.swift
    "DiagramRequest.addLimit": 8, "DiagramRequest.linkLimit": 12, "DiagramRequest.changeLimit": 8,
    "DiagramRequest.nameLimit": 30, "DiagramRequest.labelLimit": 60,  # SosiaApp/Diagram/DiagramPlanner.swift
    "SosiaToolHost.sequenceLimit": 20,  # SosiaApp/Tools/SosiaToolHost.swift
    "FontChoice.smallest": 6,  # Overlay/Views/MarkTextStyle.swift
}


class Parser:
    def __init__(self, text, names):
        self.text, self.at, self.names = text, 0, names

    def skip(self):
        while self.at < len(self.text):
            if self.text[self.at].isspace():
                self.at += 1
            elif self.text.startswith("//", self.at):
                self.at = self.text.index("\n", self.at)
            else:
                break

    def peek(self, word):
        self.skip()
        return self.text.startswith(word, self.at)

    def eat(self, word):
        if not self.peek(word):
            raise SyntaxError(f"expected {word!r} at {self.text[self.at:self.at + 60]!r}")
        self.at += len(word)

    def string(self):
        self.eat('"')
        out = []
        while self.text[self.at] != '"':
            ch = self.text[self.at]
            if ch == "\\":
                nxt = self.text[self.at + 1]
                if nxt == "(":
                    raise SyntaxError("string interpolation is not supported here")
                out.append({"n": "\n", "t": "\t"}.get(nxt, nxt))
                self.at += 2
            else:
                out.append(ch)
                self.at += 1
        self.at += 1
        return "".join(out)

    def ident(self):
        self.skip()
        m = re.compile(r"[A-Za-z_][A-Za-z0-9_.]*").match(self.text, self.at)
        if not m:
            raise SyntaxError(f"expected a name at {self.text[self.at:self.at + 60]!r}")
        self.at = m.end()
        return m.group(0).rstrip(".")

    def expr(self):
        self.skip()
        value = self.primary()
        # `[...].merging(textStyle) { old, _ in old }` keeps the left side's keys.
        if self.peek(".merging("):
            self.eat(".merging(")
            other = self.names[self.ident()]
            self.eat(")")
            self.eat("{ old, _ in old }")
            value = {**other, **value}
        return value

    def primary(self):
        t, i = self.text, self.at
        if t.startswith('"', i):
            return self.string()
        m = re.compile(r"-?[0-9][0-9_]*(\.[0-9]+)?").match(t, i)
        if m:
            self.at = m.end()
            n = m.group(0).replace("_", "")
            return float(n) if "." in n else int(n)
        if t.startswith("[", i):
            return self.collection()
        for word in ("true", "false"):
            if re.match(word + r"\b", t[i:]):
                self.at += len(word)
                return word == "true"
        if t.startswith(".string(", i) or t.startswith(".number(", i):
            self.at += 8
            value = self.expr()
            self.eat(")")
            return value
        if t.startswith(".array(", i):
            self.at += 7
            m = re.compile(r"([A-Za-z.]+)\.allCases\.map \{ \.string\(\$0\.rawValue\) \}\)").match(t, self.at)
            if m:
                self.at = m.end()
                return list(ENUMS[m.group(1)])
            m = re.compile(r"SosiaToolHost\.confirmRisks\.map \{ \.string\(\$0\.key\) \}\)").match(t, self.at)
            if m:
                self.at = m.end()
                return list(CONFIRM_RISKS)
            raise SyntaxError(f"unknown .array at {t[i:i + 80]!r}")
        if t.startswith("Double(", i):
            self.at += 7
            value = self.expr()
            self.eat(")")
            return value
        if t.startswith("oneOf(", i):
            self.at += 6
            name = self.ident()
            if name.endswith(".self"):
                name = name[:-5]
            self.eat(")")
            return {"type": "string", "enum": list(ENUMS[name])}
        if t.startswith("object(", i):
            self.at += 7
            props = self.expr()
            schema = {"type": "object", "additionalProperties": False, "properties": props}
            if self.peek(","):
                self.eat(",")
                self.eat("required:")
                required = self.expr()
                if required:
                    schema["required"] = required
            self.eat(")")
            return schema
        if t.startswith("ToolSpec(", i):
            self.at += 9
            spec = {}
            for key in ("name", "description", "inputSchema"):
                self.eat(key + ":")
                spec[key] = self.expr()
                if self.peek(","):
                    self.eat(",")
            self.eat(")")
            return spec
        name = self.ident()
        if name in self.names:
            return self.names[name]
        if name in NUMBERS:
            return NUMBERS[name]
        raise SyntaxError(f"unknown name {name!r}")

    def collection(self):
        self.eat("[")
        if self.peek(":]"):
            self.eat(":]")
            return {}
        if self.peek("]"):
            self.eat("]")
            return []
        first = self.expr()
        if self.peek(":"):
            out = {}
            key = first
            while True:
                self.eat(":")
                out[key] = self.expr()
                if self.peek(","):
                    self.eat(",")
                if self.peek("]"):
                    self.eat("]")
                    return out
                self.skip()
                key = self.expr()
        out = [first]
        while True:
            if self.peek(","):
                self.eat(",")
            if self.peek("]"):
                self.eat("]")
                return out
            out.append(self.expr())


def main():
    text = open(SOURCE).read()
    names = {"colourWords": "A colour name (" + ", ".join(INK) + ") or any hex code: #RGB, #RRGGBB, or "
                            "#RRGGBBAA to see through"}
    # The constants ToolSchemas declares before `base`, in order: each may use the ones before it.
    head = text[:text.index("private static let base")]
    for m in re.finditer(r"\n  static let (\w+)(?:: [^=]+)? = ", head):
        name = m.group(1)
        if name in names:
            continue
        parser = Parser(text, names)
        parser.at = m.end()
        try:
            names[name] = parser.expr()
        except (SyntaxError, KeyError, ValueError):
            pass  # not a literal the tools use (functions, sets of names)
    doing = names["doing"]
    parser = Parser(text, names)
    parser.at = text.index("private static let base: [ToolSpec] = ") + len("private static let base: [ToolSpec] = ")
    tools = parser.expr()
    for tool in tools:
        tool["inputSchema"]["properties"]["doing"] = doing
    out = os.path.join(HERE, "tools.json")
    with open(out, "w") as handle:
        json.dump(tools, handle, indent=1, ensure_ascii=False)
        handle.write("\n")
    chars = sum(len(t["description"]) for t in tools)
    print(f"{len(tools)} tools, {chars} characters of descriptions, "
          f"{len(json.dumps(tools))} characters as JSON -> {out}")


if __name__ == "__main__":
    sys.exit(main())
