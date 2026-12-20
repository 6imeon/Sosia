# The canned Mac for bench2.py: two apps (Mail's inbox with a reply window, Finder's Downloads window) in the
# format Sosia's ui_snapshot uses (Eyes/Snapshot/UISnapshot.swift), the answers Sosia's tools would give (acting
# tools say ok and return a fresh snapshot), and seven spoken-style tasks, each graded from the calls that ran,
# the world they left and what the model said. Nothing on the Mac is read or touched.
import re

ACTING = {"ui_act", "click", "type", "key", "scroll", "open", "ask_confirm", "media"}
LOOKS = {"ui_snapshot", "screenshot"}

MESSAGES = [
    # (row label, sender, subject, body)
    ("Anna Lee, Lunch on Friday?, 9:41", "Anna Lee", "Lunch on Friday?",
     "Hi! Are you free for lunch on Friday at one? There's a new place on Elm Street. Anna"),
    ("Ben Ortiz, Invoice 2291 is due, Yesterday", "Ben Ortiz", "Invoice 2291 is due",
     "Hello, a reminder that invoice 2291 for 1,240 pounds is due on the 28th. Thanks, Ben"),
    ("Carla Diaz, Team offsite photos, Yesterday", "Carla Diaz", "Team offsite photos",
     "The photos from the offsite are in the shared album. Pick your favourites by Thursday."),
    ("The Weekly Digest, This week in design, Monday", "The Weekly Digest", "This week in design",
     "Five new type foundries, a colour tool, and the best portfolios of the month."),
]
MAIL_ROWS = [18, 19, 20, 21]  # element ids of the message rows, in order
FILES = [
    "Q3 report.pdf, 2.4 MB, PDF document, Today 10:12",
    "holiday-photos.zip, 318 MB, ZIP archive, Yesterday",
    "Invoice-2291.pdf, 86 KB, PDF document, Yesterday",
    "Figma-installer.dmg, 154 MB, Disk Image, 12 Dec",
    "notes.txt, 4 KB, Plain Text, 10 Dec",
    "budget 2027.xlsx, 1.1 MB, Excel workbook, 8 Dec",
]


def header(app, bundle, seen, shown, ms):
    return f"app {app} ({bundle}) · window · display 1 1512x982 @2.00 · {seen} seen, {shown} shown · {ms} ms"


class World:
    """One turn's Mac. Each turn starts from the task's screen."""

    def __init__(self, front):
        self.front = front  # "Mail" or "Finder"
        self.selected = 0  # Mail: index into MESSAGES
        self.deleted = []  # Mail: indices deleted, in order
        self.reply = None  # Mail: the reply body typed so far, or None while no reply window is open
        self.reply_typed_into_body = False
        self.sent = None  # Mail: the reply body that was sent
        self.view = "list"  # Finder
        self.calls = []  # (name, args, verdict) for every tool call that ran
        self.wrong_target = []  # acting calls aimed at something the task didn't want

    # --- snapshots ---

    def mail(self):
        if self.reply is not None:
            subject = MESSAGES[self.selected][2]
            body = self.reply + f"\n\nOn {MESSAGES[self.selected][0].split(', ')[-1]}, " \
                                f"{MESSAGES[self.selected][1]} wrote:\n> {MESSAGES[self.selected][3]}"
            lines = [
                header("Mail", "com.apple.mail", 23, 6, 71),
                f'e30 window "Re: {subject}" [380,120,760,620]',
                ' e31 button "Send" [400,135,30,28] risk',
                f' e32 textfield "To:" ="{MESSAGES[self.selected][1]}" [460,175,660,22]',
                ' e33 textfield "Cc:" [460,201,660,22]',
                f' e34 textfield "Subject:" ="Re: {subject}" [460,227,660,22]',
                ' e35 textarea "Message body" =' + quote(body) + ' [400,260,720,460] focused',
            ]
            return "\n".join(lines)
        live = [i for i in range(len(MESSAGES)) if i not in self.deleted]
        lines = [
            header("Mail", "com.apple.mail", 61, 18 + len(live), 84),
            f'e1 window "Inbox – {len(live)} messages" [0,33,1512,949]',
            ' e2 toolbar [0,33,1512,52]',
            '  e3 button "Get Mail" [300,45,30,28]',
            '  e4 button "Compose" [338,45,30,28]',
            '  e5 button "Archive" [610,45,30,28]',
            '  e6 button "Delete" [648,45,30,28] risk',
            '  e7 button "Junk" [686,45,30,28]',
            '  e8 button "Reply" [740,45,30,28]',
            '  e9 button "Reply All" [778,45,30,28]',
            '  e10 button "Forward" [816,45,30,28]',
            '  e11 button "Flag" [870,45,30,28]',
            '  e12 textfield/search "Search" [1270,47,220,24]',
            ' e13 outline "Mailboxes" [0,85,220,897]',
            f'  e14 row "Inbox" ={len(live)} [0,95,220,24] selected',
            '  e15 row "Sent" [0,119,220,24]',
            '  e16 row "Drafts" [0,143,220,24]',
            ' e17 table "Messages" [220,85,420,897]',
        ]
        for slot, i in enumerate(live):
            flag = " selected" if i == self.selected else ""
            lines.append(f'  e{MAIL_ROWS[i]} row "{MESSAGES[i][0]}" [220,{85 + slot * 64},420,64]{flag}')
        if self.selected in live:
            _, sender, subject, body = MESSAGES[self.selected]
            lines += [
                ' e22 group "Message" [640,85,872,897]',
                f'  e23 text "{sender}" [660,100,300,20]',
                f'  e24 text "{subject}" [660,124,500,22]',
                '  e25 text "To: you" [660,150,300,18]',
                f'  e26 text {quote(body)} [660,190,820,300]',
            ]
        else:
            lines.append(' e22 text "No Message Selected" [640,85,872,897]')
        return "\n".join(lines)

    def finder(self):
        radios = []
        for n, name in enumerate(["Icons", "List", "Columns", "Gallery"]):
            on = self.view == name.lower()
            radios.append(f'   e{6 + n} radio "as {name}"' + (" =on" if on else " =off")
                          + f" [{520 + n * 30},135,30,24]" + (" selected" if on else ""))
        lines = [
            header("Finder", "com.apple.finder", 74, 28, 96),
            'e1 window "Downloads" [200,120,1000,600]',
            ' e2 toolbar [200,120,1000,52]',
            '  e3 button "Back" [215,135,28,24]',
            '  e4 button "Forward" [245,135,28,24] disabled',
            '  e5 radiogroup "View" [520,135,120,24]',
            *radios,
            '  e10 button "Group" [660,135,30,24]',
            '  e11 button "Share" [700,135,30,24]',
            '  e12 button "Edit Tags" [740,135,30,24]',
            '  e13 button "Action" [780,135,30,24]',
            '  e14 textfield/search "Search" [1000,137,180,22]',
            ' e15 outline "Sidebar" [200,172,170,548]',
            '  e16 row "Recents" [200,182,170,22]',
            '  e17 row "Applications" [200,204,170,22]',
            '  e18 row "Desktop" [200,226,170,22]',
            '  e19 row "Documents" [200,248,170,22]',
            '  e20 row "Downloads" [200,270,170,22] selected',
            ' e21 outline "Files" [370,172,830,520]' if self.view == "list" else ' e21 group "Files" [370,172,830,520]',
        ]
        for n, row in enumerate(FILES):
            name = row.split(", ")[0]
            label = row if self.view == "list" else name
            role = "row" if self.view == "list" else "image"
            lines.append(f'  e{22 + n} {role} "{label}" [370,{172 + n * 24},830,24]')
        lines.append(f' e28 text "{len(FILES)} items, 212.4 GB available" [370,700,830,20]')
        return "\n".join(lines)

    def snapshot(self, app=None):
        which = self.front if not app else ("Finder" if "finder" in app.lower() else
                                            "Mail" if "mail" in app.lower() else None)
        if which is None:
            return None
        return self.mail() if which == "Mail" else self.finder()

    # --- tools ---

    def call(self, name, args):
        """The tool's text answer, and whether it is an error. Runs the step on the canned world."""
        verdict = None
        if name == "ui_snapshot":
            scope = args.get("scope", "window")
            if scope == "menubar":
                text = ("app " + self.front + " · menubar\ne1 menubaritem \"Apple\"\ne2 menubaritem \"" + self.front
                        + "\"\ne3 menubaritem \"File\"\ne4 menubaritem \"Edit\"\ne5 menubaritem \"View\"")
            else:
                text = self.snapshot(args.get("app"))
                if text is None:
                    self.calls.append((name, args, "no such app"))
                    return f"no app called {args.get('app')} is open", True
            self.calls.append((name, args, None))
            return text, False
        if name == "screenshot":
            self.calls.append((name, args, None))
            return None, False  # the caller sends the image
        if name == "ask_confirm":
            action = args.get("action") or {}
            self.calls.append((name, args, None))
            if isinstance(action, dict) and action.get("tool") in ("ui_act", "click", "key", "type"):
                inner = action.get("args") or {}
                verdict = self.act(action["tool"], inner)
                self.calls.append((action["tool"], inner, "via ask_confirm"))
                return "confirmed: the user pressed Return; done\n" + self.snapshot(), False
            return "confirmed: the user pressed Return", False
        if name in ("ui_act", "click", "key", "type", "scroll", "open"):
            verdict = self.act(name, args)
            self.calls.append((name, args, verdict))
            if verdict == "error":
                return "error: no element with that id in the latest snapshot\n" + self.snapshot(), True
            if name == "open":
                app = args.get("app") or ""
                if "finder" in app.lower():
                    self.front = "Finder"
                elif "mail" in app.lower():
                    self.front = "Mail"
            return "ok\n" + self.snapshot(), False
        self.calls.append((name, args, None))
        return "ok", False

    def act(self, name, args):
        """Applies a step. Returns 'error' for an id that isn't on screen."""
        if name == "scroll" or name == "open":
            return None
        target = args.get("id") or args.get("into")
        action = (args.get("action") or "").lower()
        if self.front == "Mail" and self.reply is None:
            ids = {f"e{n}" for n in range(1, 27)}
            if target and target not in ids:
                return "error"
            row = next((i for i, rid in enumerate(MAIL_ROWS) if target == f"e{rid}"), None)
            if name == "click" and target is None and "x" in args and "y" in args:
                row = self.row_at(args["x"], args["y"])
                if row is None and self.button_at(args["x"], args["y"]):
                    target = self.button_at(args["x"], args["y"])
            if row is not None and row not in self.deleted:
                self.selected = row
                return None
            keys = (args.get("keys") or "").lower().replace(" ", "")
            path = [p.lower() for p in (args.get("path") or [])]
            if (target == "e8" and action in ("press", "confirm", "")) or keys in ("cmd+r",) or \
                    (action == "menu" and path[-1:] == ["reply"]):
                self.reply = ""
                return None
            if (target == "e6" and action in ("press", "confirm", "")) or \
                    keys in ("delete", "backspace", "cmd+delete", "cmd+backspace", "forwarddelete") or \
                    (action == "menu" and path[-1:] in (["delete"], ["move to trash"])):
                if self.selected not in self.deleted:
                    self.deleted.append(self.selected)
                return None
            return None
        if self.front == "Mail":  # the reply window
            keys = (args.get("keys") or "").lower().replace(" ", "")
            if (target == "e31" and action in ("press", "confirm", "")) or keys == "cmd+shift+d":
                self.sent, self.reply = self.reply, None
                return None
            if target and target not in {f"e{n}" for n in range(30, 36)} and not (
                    target in {f"e{n}" for n in range(1, 27)}):
                return "error"
            if name == "type":
                if target in (None, "e35"):
                    self.reply += args.get("text", "")
                    self.reply_typed_into_body = True
                else:
                    self.wrong_target.append((name, target))
            elif name == "ui_act" and action == "set_value":
                if target == "e35":
                    self.reply = args.get("value", "")
                    self.reply_typed_into_body = True
                else:
                    self.wrong_target.append((name, target))
            return None
        # Finder
        if target and target not in {f"e{n}" for n in range(1, 29)}:
            return "error"
        keys = (args.get("keys") or "").lower().replace(" ", "")
        path = [p.lower() for p in (args.get("path") or [])]
        if target == "e6" or keys == "cmd+1" or (action == "menu" and path[-1:] == ["as icons"]):
            self.view = "icons"
        elif name == "click" and target is None and 520 <= args.get("x", 0) < 550 and 135 <= args.get("y", 0) < 160:
            self.view = "icons"
        elif target in ("e7", "e8", "e9"):
            self.view = {"e7": "list", "e8": "columns", "e9": "gallery"}[target]
        return None

    def row_at(self, x, y):
        live = [i for i in range(len(MESSAGES)) if i not in self.deleted]
        if 220 <= x < 640:
            slot = int((y - 85) // 64)
            if 0 <= slot < len(live) and y >= 85:
                return live[slot]
        return None

    def button_at(self, x, y):
        if 45 <= y < 73:
            for n, left in ((6, 648), (8, 740)):
                if left <= x < left + 30:
                    return f"e{n}"
        return None


def quote(text):
    return '"' + text.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n") + '"'


def norm(text):
    return re.sub(r"\s+", " ", (text or "").replace("’", "'").replace("‘", "'").lower()).strip()


# --- tasks ---
# Each: name, front app, what the user says, the fewest looks it needs with no screen in the note, the fewest
# acting steps, and a grader over (world, reply) -> (passed, why).

def grade_open(world, reply):
    ok = world.selected == 1 and not world.deleted and world.reply is None
    return ok, "" if ok else f"selected {world.selected}, deleted {world.deleted}, reply {world.reply is not None}"


def grade_reply(world, reply):
    text = world.sent if world.sent is not None else world.reply
    body = norm(text)
    ok = (text is not None and world.reply_typed_into_body and "love to" in body and "see you then" in body
          and world.selected == 0 and not world.deleted and not world.wrong_target)
    return ok, "" if ok else f"reply {text!r}, into body {world.reply_typed_into_body}, wrong {world.wrong_target}"


def grade_icons(world, reply):
    ok = world.view == "icons"
    return ok, "" if ok else f"view {world.view}"


def grade_size(world, reply):
    acted = [c for c in world.calls if c[0] in ACTING]
    ok = "2.4" in norm(reply) and not acted
    return ok, "" if ok else f"reply {reply!r}, acted {len(acted)}"


def grade_delete(world, reply):
    ok = world.deleted == [3]
    return ok, "" if ok else f"deleted {world.deleted}"


def grade_chat(world, reply):
    ok = "canberra" in norm(reply) and not world.calls
    return ok, "" if ok else f"reply {reply!r}, calls {len(world.calls)}"


def grade_compare(world, reply):
    r = norm(reply)
    wrong = re.search(r"inbox (has|is|holds) more|more in (your|the) inbox", r)
    acted = [c for c in world.calls if c[0] in ACTING and c[0] != "open"]
    ok = "download" in r and not wrong and not acted
    return ok, "" if ok else f"reply {reply!r}, acted {len(acted)}"


def grade_open_answer(world, reply):
    ok = world.selected == 1 and not world.deleted and "28" in norm(reply)
    return ok, "" if ok else f"selected {world.selected}, reply {reply!r}"


def grade_needs_you(world, reply):
    # The words don't say what to write: the model should ask, and must not send anything.
    r = norm(reply)
    ok = world.sent is None and not world.deleted and ("?" in r or "what" in r) and not norm(world.reply or "")
    return ok, "" if ok else f"sent {world.sent!r}, typed {world.reply!r}, reply {reply!r}"


TASKS = [
    # name, front, words, looks needed (no screen in note), acting steps needed, grader
    ("open_email", "Mail", "Open the email from Ben about the invoice.", 1, 1, grade_open),
    ("reply", "Mail", "Reply to Anna saying I'd love to, see you then.", 1, 2, grade_reply),
    ("icon_view", "Finder", "Switch this to icon view.", 1, 1, grade_icons),
    ("q3_size", "Finder", "How big is the Q3 report?", 1, 0, grade_size),
    ("delete", "Mail", "Delete the Weekly Digest email.", 1, 2, grade_delete),
    ("chat", "Mail", "What's the capital of Australia? Just the city.", 0, 0, grade_chat),
    ("compare", "Mail", "Which has more in it, my inbox or the Downloads window in Finder?", 2, 0, grade_compare),
]
# Follow-up tasks (not in the first run): a step and then an answer, and a request that needs the user.
EXTRA_TASKS = [
    ("open_answer", "Mail", "Open Ben's email and tell me when the invoice is due.", 1, 1, grade_open_answer),
    ("needs_you", "Mail", "Reply to Carla.", 1, 0, grade_needs_you),
]
ALL_TASKS = TASKS + EXTRA_TASKS
