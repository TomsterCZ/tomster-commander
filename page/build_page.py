#!/usr/bin/env python3
"""Builds the public overview and release-notes page: python3 page/build_page.py -> build/page.html
Release notes come from CHANGELOG.md (newest first). Keep the feature list below up to date."""
import base64, html, pathlib, re

root = pathlib.Path(__file__).resolve().parent.parent
REPO = "https://github.com/TomsterCZ/tomster-commander"

sections=[
("Panes and navigation",[
"Two panes side by side, in the style of Total Commander: blue title bar, yellow folders, Tahoma font",
"<kbd>Tab</kbd> switches panes, <kbd>Return</kbd> or double-click opens, <kbd>Backspace</kbd> goes up",
"Arrows, Page Up/Down, Home and End move the cursor; left and right arrows jump to the top and bottom",
"Drive bar above each pane with free space and a usage bar; <kbd>⌘F1</kbd> / <kbd>⌘F2</kbd> opens the drive menu",
"External drives can be ejected safely from the drive bar, after a confirmation",
"Each pane remembers its folder, also separately for every drive",
"Choosing the drive the other pane is on mirrors that pane’s folder",
"Editable folder shortcuts above the panes, each with its own name and icon",
"Sort by name, extension, size or date by clicking a column header",
"Hidden files on or off with <kbd>⌘⇧.</kbd>; the top level of a drive always shows everything not starting with a dot",
"Branch view (<kbd>⌘B</kbd>): all files from all subfolders in one list",
"Refresh with <kbd>⌘R</kbd> or the refresh button"]),
("Look of the lists",[
"Font button: five list sizes, set for each pane separately",
"Names-only view in two columns",
"<kbd>⌘+</kbd>, <kbd>⌘−</kbd>, <kbd>⌘0</kbd> change the text size of the whole window",
"Full name shown on hover when it is cut off",
"Files carry the icon of the app that opens them",
"Compact bottom margin and top-bar buttons of equal size"]),
("Selecting",[
"<kbd>Space</kbd> marks an item and calculates the size of a folder",
"<kbd>Shift</kbd> + arrows marks a range",
"<b>Select all</b> / <b>Deselect all</b> button, also <kbd>⌘A</kbd> and <kbd>Esc</kbd>",
"<b>Select special</b>: a small window that starts with <code>*.*</code> and marks everything matching your mask",
"The status line shows how many items are marked and their size"]),
("File operations",[
"<kbd>F5</kbd> copy, <kbd>F6</kbd> move, <kbd>F7</kbd> new folder, <kbd>F8</kbd> move to Trash, as keys and as buttons",
"The MacBook top row works as F5–F8 without <kbd>fn</kbd> while the app is in front (needs Accessibility permission)",
"Rename in place with a slow second click, or from the right-click menu",
"Drag files out to other apps such as Finder, VLC or Mail",
"When a target already exists, the app asks first and moves the old one to the Trash",
"Moving within one drive is instant",
"A clear message when the target drive is read-only"]),
("Right-click menu",[
"Open, Show in Finder, Copy path",
"<b>Play in VLC</b>: send one or twenty marked videos, music files or folders to VLC as one playlist (needs VLC)",
"Copy to other pane, Move to other pane, Rename, New folder, Move to Trash"]),
("Job queue and action log",[
"Copies and moves run one after another in a queue, with progress for each item, speed and time left",
"Jobs can be paused and cancelled; a cancelled copy leaves no half-written file",
"A warning before quitting while jobs are still running",
"Action log of what was done, when, from where, to where and with what result; it can be cleared"]),
("Archives",[
"ZIP, RAR, ARJ, 7z and TAR (also .tar.gz, .tar.bz2, .tar.xz, CAB, LZH) open like folders",
"<kbd>F5</kbd> out of an archive unpacks it, shown in the queue like any copy",
"Opening a file inside an archive opens a temporary copy",
"Archives split into parts are read as one: <code>.part1.rar</code>, <code>.r00</code>, <code>.z01</code>, <code>.a01</code>, <code>.001</code>",
"Passwords for ZIP and ARJ",
"ARJ is read by the app’s own code; the other formats use the library built into macOS",
"Unpacked files keep the “downloaded from the internet” mark of their archive"]),
("Search",[
"<kbd>⌘F</kbd> or <kbd>⌥F7</kbd>, in a window that looks like the main one",
"Starts with <code>*.*</code>; several masks can be combined, plain text means “contains”",
"With or without subfolders and hidden files; results appear while searching",
"Go to the file in the pane, show it in Finder or copy its path"]),
("Disk analyzer",[
"A map of what takes up space, for a folder or a whole drive",
"Colours and totals by category: photos, videos, music, programs, documents, archives, other",
"Click a folder to zoom in, see its biggest files, or show it in a pane"]),
("Previews",[
"Hover over an image for a thumbnail",
"Hover over a video for a strip of ten frames (formats such as MKV or AVI need <code>ffmpeg</code>)"]),
("Setup",[
"A guided first-run screen for the Accessibility and Full Disk Access permissions",
"Own app icon"]),
]

CSS = """<style>
:root{--bg:#f4f3ea;--card:#fff;--ink:#1f2328;--mute:#5d646c;--blue:#3f76a6;--line:#dedbcb}
@media(prefers-color-scheme:dark){:root{--bg:#17191c;--card:#1f2226;--ink:#e8e9eb;--mute:#a4abb3;--blue:#8cbbe2;--line:#33373d}}
:root[data-theme=dark]{--bg:#17191c;--card:#1f2226;--ink:#e8e9eb;--mute:#a4abb3;--blue:#8cbbe2;--line:#33373d}
:root[data-theme=light]{--bg:#f4f3ea;--card:#fff;--ink:#1f2328;--mute:#5d646c;--blue:#3f76a6;--line:#dedbcb}
body{margin:0;background:var(--bg);color:var(--ink);font:16px/1.55 Tahoma,-apple-system,sans-serif}
main{max-width:900px;margin:0 auto;padding:32px 20px 60px}
h1{margin:0 0 4px;font-size:30px} h2{margin:36px 0 10px;font-size:21px} h4{margin:10px 0 2px;font-size:14px} h3{margin:22px 0 6px;font-size:16px;color:var(--blue)}
a{color:var(--blue)} p{margin:8px 0} .mute{color:var(--mute);font-size:14px}
.box{background:var(--card);border:1px solid var(--line);border-radius:10px;padding:14px 18px;margin:18px 0}
img{display:block;width:100%;height:auto;margin-top:18px}
pre{background:var(--bg);border:1px solid var(--line);border-radius:8px;padding:10px 12px;overflow-x:auto;font-size:13px}
ul{margin:0;padding-left:20px} li{margin:3px 0}
kbd,code{font-family:ui-monospace,Menlo,monospace;font-size:.85em;border:1px solid var(--line);border-radius:4px;padding:0 4px;background:var(--card)}
.tag{display:inline-block;background:var(--blue);color:var(--bg);border-radius:999px;padding:2px 12px;font-weight:bold;font-size:14px}
</style>"""

def inline(s):
    s = html.escape(s, quote=False)
    s = re.sub(r"`([^`]+)`", r"<code>\1</code>", s)
    return re.sub(r"\*\*([^*]+)\*\*", r"<b>\1</b>", s)

releases = []          # (version, date, [html lines])
for line in (root / "CHANGELOG.md").read_text().splitlines():
    m = re.match(r"## \[(\d+\.\d+\.\d+)\] - (\S+)", line)
    if m:
        releases.append((m[1], m[2], []))
    elif releases and line.startswith("### "):
        releases[-1][2].append(f"<h4>{inline(line[4:])}</h4>")
    elif releases and line.startswith("- "):
        releases[-1][2].append(f"<li>{inline(line[2:])}</li>")
    elif releases and line.strip():
        releases[-1][2].append(f"<p>{inline(line)}</p>")

def block(version, date, lines):
    body = re.sub(r"((?:<li>.*?</li>)+)", r"<ul>\1</ul>", "".join(lines))
    return f'<section><h3><a href="{REPO}/releases/tag/v{version}">Version {version}</a> <span class="mute">{date}</span></h3>{body}</section>'

version, date, _ = releases[0]
notes = "".join(block(*r) for r in releases)
features = "".join(f"<section><h3>{t}</h3><ul>{''.join(f'<li>{i}</li>' for i in items)}</ul></section>" for t, items in sections)
shot = base64.b64encode((root / "page/screenshot.jpg").read_bytes()).decode()

page = f"""<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>Tomster Commander</title>
<meta name="claude:search" content="Release notes and overview of Tomster Commander, a two-pane file manager for macOS similar to Total Commander. Shows the latest version, the GitHub link, how to build it, a screenshot, what changed in each release and a detailed list of features.">
{CSS}</head><body><main>
<h1>Tomster Commander</h1>
<p>A two-pane file manager for macOS in the spirit of Total Commander.</p>
<p><span class="tag">Latest: {version}</span> <span class="mute">released {date}</span></p>
<div class="box">
<p><b>Source code:</b> <a href="{REPO}">github.com/TomsterCZ/tomster-commander</a></p>
<p class="mute">The repository is private. The link works only after you have been invited as a collaborator.</p>
<p>You need macOS 13 or later and Apple’s Command Line Tools (<code>xcode-select --install</code>). Then:</p>
<pre>gh repo clone TomsterCZ/tomster-commander
cd tomster-commander
./build.sh</pre>
<p class="mute">This builds the app and installs it in Applications. You can also ask Claude Code to do it for you.</p>
</div>
<img alt="Tomster Commander main window with two panes of demo files" src="data:image/jpeg;base64,{shot}">
<h2>Release notes</h2>
{notes}
<h2>All features in {version}</h2>
{features}
</main></body></html>"""
(root / "build").mkdir(exist_ok=True)
(root / "build/page.html").write_text(page)
print(version, len(releases), "releases,", len(page), "bytes")
