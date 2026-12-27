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
"A drive that can no longer be read is left at once and the panel returns to the computer’s drive",
"Choosing the drive the other panel is on mirrors that panel’s folder; the drive menu opens on that drive, so <kbd>⌘F1</kbd> and <kbd>Return</kbd> is enough",
"Panels refresh themselves when you switch back to the app, and within seconds when a folder changes while you work",
"Editable folder shortcuts above the panels, each with its own name and icon",
"Sort by name, extension, size or date by clicking a column header",
"Hidden files and folders on or off with the eye button or <kbd>⌘⇧.</kbd>; the top level of a drive always shows everything not starting with a dot",
"Branch view (<kbd>⌘B</kbd>): all files from all subfolders in one list",
"Refresh with <kbd>⌘R</kbd> or the refresh button"]),
("Look of the lists",[
"Font button: five list sizes, set for each panel separately",
"Names-only view in two columns: runs top to bottom, then to the right, scrolls sideways; arrows move as they point",
"<kbd>⌘+</kbd>, <kbd>⌘−</kbd>, <kbd>⌘0</kbd> change the text size of the whole window",
"Full name shown on hover when it is cut off",
"Files carry the icon of the app that opens them",
"Compact bottom margin and top-bar buttons of equal size"]),
("Selecting",[
"<kbd>Space</kbd> marks an item and calculates the size of a folder",
"<kbd>Shift</kbd> + arrows or <kbd>Shift</kbd>-click marks a range",
"Round <b>Select all</b> and <b>Deselect all</b> buttons at the top, also <kbd>⌘A</kbd> and <kbd>Esc</kbd>",
"<b>Select special</b>: a small window that starts with <code>*.*</code> and marks everything matching your mask",
"The status line shows how many items are marked and their size"]),
("File operations",[
"<kbd>F5</kbd> copy, <kbd>F6</kbd> move, <kbd>F7</kbd> new folder, <kbd>F8</kbd> move to Trash, as keys and as buttons",
"<kbd>⇧F8</kbd> deletes permanently, after asking",
"On a drive without a Trash, such as an NTFS one, <kbd>F8</kbd> says the files will be deleted permanently",
"The MacBook top row works as F5–F8 without <kbd>fn</kbd> while the app is in front (needs Accessibility permission)",
"Rename in place with a slow second click, or from the right-click menu; a taken name asks before replacing",
"Drag files out to other apps such as Finder, VLC or Mail",
"When a target already exists, the app asks first and moves the old one to the Trash",
"Moving within one drive is instant",
"A clear message when the target drive is read-only"]),
("Right-click menu",[
"Open, Show in Finder, Copy path",
"<b>Play in VLC</b>: send one or twenty marked videos, music files or folders to VLC as one playlist (needs VLC)",
"<kbd>F3</kbd> shows any file as text, as a hex dump or as a picture; <kbd>F4</kbd> edits a text file",
"Copy to other panel, Move to other panel, Rename, New folder, Move to Trash",
"Drag files onto the other panel, or onto a folder that lights up, to copy them; hold <kbd>⇧</kbd> to move them instead; drops from Finder work too"]),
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
"Your route point by point, positions rounded to about 1 km, coloured by year; visited countries light up",
"Flights are recognised by long distance in short time: they arc, the way over ground runs straight, with flights and km flown counted",
"Time slider, years list, playback, zoom and three map projections; everything stays on your Mac",
"Choose the folder in a Commander-style list, starting where you are",
"Rest the pointer on a point to see photos taken there",
"A playhead on the time axis during playback",
"Export the playback, with your filters, as an MP4 video"]),
("iPhone",[
"Your iPhone appears as a drive, over the same Wi-Fi or a cable, with its camera roll",
"A <b>+ iPhone</b> button in the drive bar shows how to set it up, and goes away once the phone is there",
"<b>iPhone Diagnostics</b>: test the Wi-Fi connection and copy a report; an interrupted copy is retried",
"Browse, hover to see photos, open a file, or copy with F5; nothing on the phone is changed",
"The phone must already trust this Mac, with “Show this iPhone when on Wi-Fi” switched on in Finder"]),
("NTFS drives",[
"A pen next to an NTFS drive turns on writing, after your Mac password",
"Everything it needs is inside the app; nothing else to install"]),
("Previews",[
"Hover over an image for a thumbnail",
"Hover over a video for a strip of ten frames (formats such as MKV or AVI need <code>ffmpeg</code>)"]),
("Setup",[
"Every window remembers its size and position",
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
.source{margin-top:18px}
.source p{margin:6px 0}
pre{background:#000;border:1px solid var(--line);border-radius:10px;padding:14px;overflow-x:auto;font-size:13px;color:var(--lime)}
.release{margin-bottom:14px}
h3{margin:0 0 8px;font-size:17px}
.columns{display:flex;flex-direction:column;gap:14px}
.feature{width:100%}
.feature h3{display:flex;align-items:center;gap:10px;font-size:18px;padding-bottom:10px;border-bottom:1px solid var(--line);margin-bottom:6px}
.ico{display:inline-grid;place-items:center;width:34px;height:34px;border-radius:10px;background:rgba(212,247,22,.12);font-size:18px}
.feature ul{list-style:none;padding:0;font-size:15px;display:grid;grid-template-columns:repeat(auto-fit,minmax(min(100%,380px),1fr));column-gap:28px}
.feature li{position:relative;padding:7px 0 7px 20px;margin:0;border-bottom:1px solid rgba(255,255,255,.05)}
.feature li::before{content:"";position:absolute;left:2px;top:16px;width:7px;height:7px;border-radius:2px;background:var(--lime)}
summary{cursor:pointer;color:var(--lime);margin:6px 0 16px}
h2{scroll-margin-top:16px}
ul{margin:0;padding-left:18px} li{margin:4px 0} li::marker{color:var(--lime)}
.mute{color:var(--mute);font-size:14px;font-weight:400}
kbd,code{font-family:ui-monospace,Menlo,monospace;font-size:.84em;background:#1a1e2a;border-radius:5px;padding:1px 5px}
pre code{background:none}
.latest{display:flex;justify-content:center;align-items:center;gap:12px;margin-top:14px}.latest .tag{margin-top:0;text-decoration:none}.latest .tag:hover{background:var(--lime);color:var(--bg)}
.facts{font-size:15px;margin-top:14px}.facts b{color:var(--lime)}
main{max-width:1040px;padding-top:16px}
header{text-align:left}
.brand{display:flex;align-items:center;gap:14px;flex-wrap:wrap}
.brand .logo{width:58px;height:58px;border-radius:14px;box-shadow:0 0 24px rgba(212,247,22,.28)}
.brand h1{margin:0;font-size:27px;line-height:1.15}
header .brand .name p{margin:0;font-size:15px}
.brand .latest{margin:0 0 0 auto;gap:10px;white-space:nowrap}
.brand .latest .mute{font-size:12px}
header /* the tour is sized so that it fits on the first screen, under the header */
header,main .source,main #demo{width:100%;max-width:max(min(100%,720px),min(100%,calc((100vh - 120px) * 1100 / 650)));margin-left:auto;margin-right:auto}
main #demo{margin-top:14px}
@media (max-width:640px){.brand .latest{margin:0;align-items:flex-start;width:100%}}
</style>"""

def inline(s):
    s = html.escape(s, quote=False)
    s = re.sub(r"`([^`]+)`", r"<code>\1</code>", s)
    return re.sub(r"\*\*([^*]+)\*\*", r"<b>\1</b>", s)

releases = []          # (version, date, [html lines])
for line in (root / "CHANGELOG.md").read_text().splitlines():
    m = re.match(r"## \[(\d+\.\d+\.\d+)\] - (\S+(?: \d\d:\d\d)?)", line)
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
notes = "".join(block(*r) for r in releases[:3])
older = "".join(block(*r) for r in releases[3:])
if older:
    notes += f'<details><summary>Older versions ({len(releases) - 3})</summary>{older}</details>'
# Features by theme; every section above must be listed here once.
groups = [
    ("files", "Working with files", [("Panels and navigation", "🗂"), ("Selecting", "✅"), ("File operations", "📦"), ("Right-click menu", "🖱"), ("Job queue and action log", "⏱"), ("Archives", "🗜")]),
    ("find", "Finding and viewing", [("Search", "🔍"), ("Look of the lists", "🔤"), ("Previews", "🖼")]),
    ("tools", "Built-in tools", [("Disk analyzer", "📊"), ("Travel map", "🌍"), ("iPhone", "📱"), ("NTFS drives", "💽")]),
    ("more", "Setup", [("Setup", "⚙️")]),
]
lists = dict(sections)
assert sorted(lists) == sorted(t for _, _, members in groups for t, _ in members), "a feature section is missing from groups"

def feature(title, icon):
    items = "".join(f"<li>{i}</li>" for i in lists[title])
    return f'<section class="card feature"><h3><span class="ico" aria-hidden="true">{icon}</span>{title}</h3><ul>{items}</ul></section>'

features = "".join(f'<h2 id="{key}">{name}</h2><div class="columns">{"".join(feature(*m) for m in members)}</div>' for key, name, members in groups)
logo = base64.b64encode((root / "page/logo.png").read_bytes()).decode()
demo = (root / "page/demo.html").read_text()      # the animated 30-second tour
for icon in (root / "page/icons").glob("*.png"):              # the icons the app itself shows
    demo = demo.replace(f"%i_{icon.stem}%", "data:image/png;base64," + base64.b64encode(icon.read_bytes()).decode())
for sym in (root / "page/sym").glob("*.png"):                # the app's button symbols
    demo = demo.replace(f"%s_{sym.stem}%", "data:image/png;base64," + base64.b64encode(sym.read_bytes()).decode())
for shot in (root / "page/vlc").glob("*.jpg"):                  # real VLC window, three moments
    demo = demo.replace(f"%vlc{shot.stem}%", "data:image/jpeg;base64," + base64.b64encode(shot.read_bytes()).decode())
demo = demo.replace("%appicon%", "data:image/png;base64," + base64.b64encode((root / "page/logo.png").read_bytes()).decode())
for strip in (root / "page/media").glob("strip_*.jpg"):        # ten frames of a real video
    demo = demo.replace(f"%{strip.stem}%", "data:image/jpeg;base64," + base64.b64encode(strip.read_bytes()).decode())
for photo in (root / "page/photos").glob("*.jpg"):              # scenery only, no people, metadata removed
    demo = demo.replace(f"%{photo.stem}%", "data:image/jpeg;base64," + base64.b64encode(photo.read_bytes()).decode())


page = f"""<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>Tomster Commander</title>
<meta name="description" content="Tomster Commander, much more than a file manager for macOS: latest version, release notes and features.">
<link rel="icon" type="image/png" href="data:image/png;base64,{logo}">
{CSS}</head><body><main>
<header>
<div class="brand">
<img class="logo" alt="Tomster Commander icon: two green eyes on a black tile" src="data:image/png;base64,{logo}">
<div class="name"><h1>Tomster Commander</h1><p>Much more than a file manager for macOS. <span class="mute">Apple Silicon · macOS 13 or later</span></p></div>
<div class="latest"><span class="mute">{date}</span><a class="tag" href="#notes">Version {version}</a></div>
</div>
</header>
<div class="card source">
<p><b>Source code:</b> <a href="{REPO}">github.com/TomsterCZ/tomster-commander</a></p>
<p>You need macOS 13 or later and Apple’s Command Line Tools (<code>xcode-select --install</code>). Then:</p>
<pre>git clone {REPO}
cd tomster-commander
./build.sh</pre>
<p class="mute">This builds the app and installs it in Applications.</p>
</div>
{demo}
{features}
<h2 id="notes">Release notes</h2>
{notes}
</main></body></html>"""
(root / "build").mkdir(exist_ok=True)
(root / "build/page.html").write_text(page)
# The travel map in the animation is the app's own map page, fed with a made-up trip.
import json, shutil, datetime as dt
(root / "build/map").mkdir(parents=True, exist_ok=True)
TRIP = [(50.08,14.43,"2019-03-02","CZE"),(48.86,2.35,"2019-05-11","FRA"),(51.51,-0.13,"2019-05-19","GBR"),(64.13,-21.9,"2019-08-02","ISL"),
        (50.08,14.43,"2019-09-01","CZE"),(41.39,2.17,"2020-02-14","ESP"),(38.72,-9.14,"2020-02-20","PRT"),(50.08,14.43,"2020-03-01","CZE"),
        (37.98,23.73,"2021-06-05","GRC"),(50.08,14.43,"2021-06-20","CZE"),(40.71,-74.0,"2022-09-01","USA"),(25.76,-80.19,"2022-09-08","USA"),
        (21.16,-86.85,"2022-09-15","MEX"),(19.43,-99.13,"2022-09-25","MEX"),(37.77,-122.42,"2023-04-03","USA"),(21.31,-157.86,"2023-04-12","USA"),
        (35.68,139.69,"2023-04-25","JPN"),(50.08,14.43,"2023-05-05","CZE"),(30.04,31.24,"2024-01-11","EGY"),(-1.29,36.82,"2024-01-19","KEN"),
        (-33.92,18.42,"2024-02-02","ZAF"),(50.08,14.43,"2024-02-15","CZE"),(13.75,100.5,"2025-01-10","THA"),(-8.65,115.22,"2025-01-18","IDN"),
        (-33.87,151.21,"2025-02-03","AUS"),(-36.85,174.76,"2025-02-12","NZL"),(-33.45,-70.67,"2025-02-25","CHL"),(-22.91,-43.17,"2025-03-08","BRA"),
        (50.08,14.43,"2025-03-20","CZE")]
day = lambda d: (dt.date.fromisoformat(d) - dt.date(2000, 1, 1)).days
import math
def far(a, b):
    r = math.pi / 180
    x = math.sin((b[0]-a[0])*r/2)**2 + math.cos(a[0]*r)*math.cos(b[0]*r)*math.sin((b[1]-a[1])*r/2)**2
    return 12742 * math.asin(math.sqrt(x))
stops = [[la, lo, day(d), day(d) + 3, 12 + (i * 37) % 260, cc, 0, int(i > 0 and far(TRIP[i-1], (la, lo)) >= 900)]
         for i, (la, lo, d, cc) in enumerate(TRIP)]
data = json.dumps({"stops": stops, "epoch": "2000-01-01", "points": sum(s[4] for s in stops)}, separators=(",", ":"))
shutil.rmtree(root / "build/map/photos", ignore_errors=True)
shutil.copytree(root / "page/mapphotos", root / "build/map/photos")
samples = json.dumps([f"photos/{p.name}" for p in sorted((root / "page/mapphotos").glob("*.jpg"))])
data = data[:-1] + ',"samples":' + samples + "}"
world = (root / "Resources/map/index.html").read_text().replace("/*__DATA__*/null", data).replace("__PRIVACY__", "A made-up trip")
(root / "build/map/index.html").write_text(world)
shutil.copy(root / "page/media/dive.mp4", root / "build/map/dive.mp4")
shutil.copytree(root / "Resources/map/data", root / "build/map/data", dirs_exist_ok=True)
import hashlib                       # a new map or new photos must not be served from the browser's cache
page = page.replace("%mapv%", hashlib.sha1(world.encode()).hexdigest()[:8])
(root / "build/page.html").write_text(page)
print(version, len(releases), "releases,", len(page), "bytes")
