#!/usr/bin/env python3
"""Bundles each look into one self-contained file in mockups/ (the styles and the engine inlined), so a look
opens from disk, in a preview pane or from a share, with nothing beside it. Run: python3 mockups/src/build.py"""
import pathlib

src = pathlib.Path(__file__).resolve().parent
out = src.parent
css = (src / "shared" / "mock.css").read_text()
js = (src / "shared" / "mock.js").read_text()
for page in sorted(src.glob("*.html")):
    html = page.read_text()
    link, script = '<link rel="stylesheet" href="shared/mock.css">', '<script src="shared/mock.js"></script>'
    if page.name != "index.html":
        assert link in html and script in html, page.name
    html = html.replace(link, "<style>\n" + css + "</style>").replace(script, "<script>\n" + js + "</script>")
    (out / page.name).write_text(html)
    print("built", page.name, f"{len(html) // 1024} KB")
