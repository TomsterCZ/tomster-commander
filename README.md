# Tomster Commander

A two-pane file manager for macOS in the spirit of Total Commander, written in Swift and SwiftUI.

## Features

- Two panes with drive bar, folder shortcuts and Total Commander keys
- Copy and move through a job queue with pause and cancel, plus an action log
- Archives (ZIP, RAR, ARJ, 7z, TAR) open like folders; copying out unpacks them. Read-only. Split archives work; passwords for ZIP and ARJ only
- File search with masks such as `*.jpg;*.png`
- Disk analyzer showing what takes up space, by file category
- Right-click **Play in VLC** for the marked videos or music
- Hover previews for images and videos

## Requirements

- macOS 13 or later
- Swift 5.9 or later (Xcode or Command Line Tools)
- Optional: `ffmpeg` (`brew install ffmpeg`) for previews of formats macOS cannot decode, such as MKV or AVI

## Build

```sh
./build.sh                # build, sign and install to /Applications
./build.sh --no-install   # build only, into build/
```

The script signs with a self-signed certificate named `Tomster Commander Dev` if one exists, so macOS permissions survive rebuilds. Otherwise it signs ad hoc.

## Permissions

- **Accessibility** (optional): lets the top-row keys act as F5–F8 without holding `fn`.
- **Full Disk Access** (optional): browse all folders without a prompt for each.

## Keys

| Key | Action |
| --- | --- |
| `F5` / `F6` / `F7` / `F8` | Copy / Move / New folder / Delete |
| `Tab` | Switch pane |
| `Return` / `Backspace` | Open / Go up |
| `Space` | Mark item (and calculate folder size) |
| `Shift` + arrows | Mark a range |
| `⌘A` / `Esc` | Mark all / Clear marks (also the **Select all** button) |
| `⌘F` or `⌥F7` | Find files |
| `⌘B` | Branch view |
| `⌘R` | Refresh |
| `⌘⇧.` | Show or hide hidden files |
| `⌘F1` / `⌘F2` | Choose left / right drive |
| `⌘+` / `⌘-` / `⌘0` | Font size |

## Versioning and releases

Versions follow [Semantic Versioning](https://semver.org). Changes are recorded in [CHANGELOG.md](CHANGELOG.md).

To release: add a `## [X.Y.Z] - YYYY-MM-DD` section to the changelog, commit, then run `./release.sh X.Y.Z`. Then update the feature list in `page/build_page.py`, run it, and republish `build/page.html` to the release-notes page.
