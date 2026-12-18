#!/usr/bin/env python3
"""Builds the public overview and release-notes page: python3 page/build_page.py -> build/page.html
GitHub publishes it on every push to main (.github/workflows/pages.yml).
Release notes come from CHANGELOG.md (newest first). Keep the feature list below up to date."""
import base64, html, pathlib, re

root = pathlib.Path(__file__).resolve().parent.parent
REPO = "https://github.com/TomsterCZ/tomster-commander"

sections=[
("Panels and navigation",[
"Two panels side by side: blue title bar, yellow folders, Tahoma font",
"<kbd>Tab</kbd> switches panels, <kbd>Return</kbd> or double-click opens, <kbd>Backspace</kbd> goes up",
"Arrows, Page Up/Down, Home and End move the cursor; left and right arrows jump to the top and bottom",
"Drive bar above each panel with free space and a usage bar; <kbd>⌘F1</kbd> / <kbd>⌘F2</kbd> opens the drive menu",
"External drives can be ejected safely from the drive bar, after a confirmation",
"Each panel remembers its folder, also separately for every drive",
"Choosing the drive the other panel is on mirrors that panel’s folder",
"Editable folder shortcuts above the panels, each with its own name and icon",
"Sort by name, extension, size or date by clicking a column header",
"Hidden files on or off with <kbd>⌘⇧.</kbd>; the top level of a drive always shows everything not starting with a dot",
"Branch view (<kbd>⌘B</kbd>): all files from all subfolders in one list",
"Refresh with <kbd>⌘R</kbd> or the refresh button"]),
("Look of the lists",[
"Font button: five list sizes, set for each panel separately",
"Names-only view in two columns",
"<kbd>⌘+</kbd>, <kbd>⌘−</kbd>, <kbd>⌘0</kbd> change the text size of the whole window",
"Full name shown on hover when it is cut off",
"Files carry the icon of the app that opens them",
"Compact bottom margin and top-bar buttons of equal size"]),
("Selecting",[
"<kbd>Space</kbd> marks an item and calculates the size of a folder",
"<kbd>Shift</kbd> + arrows marks a range",
"Round <b>Select all</b> and <b>Deselect all</b> buttons at the top, also <kbd>⌘A</kbd> and <kbd>Esc</kbd>",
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
"Copy to other panel, Move to other panel, Rename, New folder, Move to Trash"]),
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
"Go to the file in the panel, show it in Finder or copy its path"]),
("Disk analyzer",[
"A map of what takes up space on a drive: pick the internal disk or an external one",
"Colours and totals by category: photos, videos, music, programs, documents, archives, other",
"Click a folder to zoom in, see its biggest files, or show it in a panel"]),
("Travel map",[
"A globe button: pick a folder and its photos and videos are drawn as journeys on a world map",
"Curved arrows from stop to stop in time order, coloured by year; visited countries light up",
"Time slider, years list, playback, zoom and three map projections; everything stays on your Mac"]),
("NTFS drives",[
"A pen next to the drive enables writing (needs your own NTFS mount helper)"]),
("Previews",[
"Hover over an image for a thumbnail",
"Hover over a video for a strip of ten frames (formats such as MKV or AVI need <code>ffmpeg</code>)"]),
("Setup",[
"A guided first-run screen for the Accessibility and Full Disk Access permissions",
"Own app icon"]),
]

CSS = """<style>
:root{color-scheme:dark;--bg:#07080c;--card:#10121a;--ink:#e9ebf1;--mute:#969cab;--lime:#d4f716;--line:#222634}
*{box-sizing:border-box}
body{margin:0;background:radial-gradient(900px 420px at 50% -80px,rgba(212,247,22,.13),transparent 70%),var(--bg);color:var(--ink);font:16px/1.6 -apple-system,BlinkMacSystemFont,"Segoe UI",sans-serif}
main{max-width:960px;margin:0 auto;padding:48px 20px 80px}
header{text-align:center}
.logo{width:132px;height:132px;border-radius:30px;box-shadow:0 0 60px rgba(212,247,22,.28)}
h1{margin:18px 0 2px;font-size:clamp(32px,6vw,48px);letter-spacing:-.02em;line-height:1.15}
header p{margin:6px 0;color:var(--mute);font-size:18px}
.tag{display:inline-block;margin-top:14px;border:1px solid var(--lime);color:var(--lime);border-radius:999px;padding:3px 16px;font-size:14px;font-weight:600}
h2{margin:56px 0 16px;font-size:24px}
a{color:var(--lime)}
.card{background:var(--card);border:1px solid var(--line);border-radius:14px;padding:18px 22px}
.source{margin-top:36px}
.source p{margin:6px 0}
pre{background:#000;border:1px solid var(--line);border-radius:10px;padding:14px;overflow-x:auto;font-size:13px;color:var(--lime)}
.release{margin-bottom:14px}
h3{margin:0 0 8px;font-size:17px}
.grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(min(100%,420px),1fr));gap:14px}
ul{margin:0;padding-left:18px} li{margin:4px 0} li::marker{color:var(--lime)}
.mute{color:var(--mute);font-size:14px;font-weight:400}
kbd,code{font-family:ui-monospace,Menlo,monospace;font-size:.84em;background:#1a1e2a;border-radius:5px;padding:1px 5px}
pre code{background:none}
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
    elif releases and line.startswith("- "):
        releases[-1][2].append(f"<li>{inline(line[2:])}</li>")
    elif releases and line.strip():
        releases[-1][2].append(f"<p>{inline(line)}</p>")

def block(version, date, lines):
    body = re.sub(r"((?:<li>.*?</li>)+)", r"<ul>\1</ul>", "".join(lines))
    return f'<section class="card release"><h3><a href="{REPO}/releases/tag/v{version}">Version {version}</a> <span class="mute">{date}</span></h3>{body}</section>'

version, date, _ = releases[0]
notes = "".join(block(*r) for r in releases)
features = "".join(f"<section class='card'><h3>{t}</h3><ul>{''.join(f'<li>{i}</li>' for i in items)}</ul></section>" for t, items in sections)
logo = base64.b64encode((root / "page/logo.png").read_bytes()).decode()
demo = (root / "page/demo.html").read_text()      # the animated 30-second tour
for icon in (root / "page/icons").glob("*.png"):              # the icons the app itself shows
    demo = demo.replace(f"%i_{icon.stem}%", "data:image/png;base64," + base64.b64encode(icon.read_bytes()).decode())
for photo in (root / "page/photos").glob("*.jpg"):              # scenery only, no people, metadata removed
    demo = demo.replace(f"%{photo.stem}%", "data:image/jpeg;base64," + base64.b64encode(photo.read_bytes()).decode())

page = f"""<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>Tomster Commander</title>
<meta name="description" content="Tomster Commander, a two-panel file manager for macOS: latest version, release notes and features.">
<link rel="icon" type="image/png" href="data:image/png;base64,{logo}">
{CSS}</head><body><main>
<header>
<img class="logo" alt="Tomster Commander icon: two green eyes on a black tile" src="data:image/png;base64,{logo}">
<h1>Tomster Commander</h1>
<p>A two-panel file manager for macOS.</p>
<span class="tag">Version {version} · {date}</span>
</header>
<div class="card source">
<p><b>Source code:</b> <a href="{REPO}">github.com/TomsterCZ/tomster-commander</a></p>
<p>You need macOS 13 or later and Apple’s Command Line Tools (<code>xcode-select --install</code>). Then:</p>
<pre>git clone {REPO}
cd tomster-commander
./build.sh</pre>
<p class="mute">This builds the app and installs it in Applications. You can also ask Claude Code to do it for you.</p>
</div>
{demo}
<h2>Release notes</h2>
{notes}
<h2>All features</h2>
<div class="grid">{features}</div>
</main></body></html>"""
(root / "build").mkdir(exist_ok=True)
(root / "build/page.html").write_text(page)
print(version, len(releases), "releases,", len(page), "bytes")
