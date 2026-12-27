# Tomster Commander

Much more than a file manager for macOS. Written in Swift and SwiftUI.

**[Overview and release notes](https://tomstercz.github.io/tomster-commander/)**

## Features

- Two panels with drive bar, folder shortcuts and function-key commands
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

## iPhone

A trusted iPhone on the same Wi-Fi (switch on “Show this iPhone when on Wi-Fi” in Finder) or on a cable appears as a drive with its camera roll, read-only.

### Testing iPhone Wi-Fi in 0.5.8 (OpenAI Codex)

Open **Tomster Commander → iPhone Diagnostics…**. Click **Test connection** to read the DCIM folder attributes without scanning photos. While an iPhone pane is open, a 15-second timer checks the connection when idle. You can turn it off here. It cannot force iOS to stay awake.

1. Unplug the phone, keep it unlocked and open a photo folder. Compare `live.names` (directory read) with `live.rows` (sorted names published to the pane). Scroll and watch `live.batch` and `live.ready`. Size and date sorting request all remaining metadata. Return to name sorting to stop that work.
2. Hover briefly, then linger on one photo. The app tries 32, 64, 128 and 256 KiB as needed. Check `preview.prefix` for bytes read and `preview.done` for reused bytes and transfer speed. If unavailable, continued hover can fetch the full image. Leaving cancels the request between reads.
3. Lock and wake the phone. Try copying a large video with F5. Reconnection attempts during a copy wait up to 60 seconds in total, plus time spent in system calls. A verified resume continues the temporary file within that job. Failure or cancellation removes the temporary file. No resume across app launches.
4. Click **Copy report** before quitting. Compare with idle checks disabled if needed. The report holds the last 600 events and session counters. It includes the OS version, timestamps, sizes, timings and error codes. Nothing is sent automatically.

To compare connection modes, sort by name and refresh the same folder with ⌘R before sorting by date in each mode. The experimental second connection is off by default. Changing the switch resets the connection after current work releases it. Compare `lanes`, `rowsPerSec`, `maxStatMs` and `waitMs` in the report. On a second-channel failure the app falls back to one connection. Toggle off and on to retry. No speedup is assumed.

Only requested folders are read. Branch view, folder size and copying folders explicitly request recursive reads. No companion app, persistent photo index or thumbnail archive is used.

## NTFS drives

The pen next to an NTFS drive turns on writing. It asks for an administrator password. The app carries [FUSE-T](https://www.fuse-t.org) and ntfs-3g itself (Apple Silicon); licences are in `Vendor/ntfs`. FUSE-T is free for non-commercial use only.

## Permissions

- **Accessibility** (optional): lets the top-row keys act as F5–F8 without holding `fn`.
- **Full Disk Access** (optional): browse all folders without a prompt for each.

## Keys

| Key | Action |
| --- | --- |
| `F5` / `F6` / `F7` / `F8` | Copy / Move / New folder / Delete |
| `⇧F8` | Delete permanently, without the Trash (asks first) |

On a drive without a Trash, such as an NTFS one, `F8` says so and deletes permanently once you confirm.
| `Tab` | Switch panel |
| `Return` / `Backspace` | Open / Go up |
| `Space` | Mark item (and calculate folder size) |
| `Shift` + arrows or `Shift`-click | Mark a range |
| `⌘A` / `Esc` | Mark all / Clear marks (also round buttons at the top) |
| `⌘F` or `⌥F7` | Find files |
| `⌘B` | Branch view |
| `⌘R` | Refresh |
| `⌘⇧.` | Show or hide hidden files (also the eye button) |
| `⌘F1` / `⌘F2` | Choose left / right drive |
| `⌘+` / `⌘-` / `⌘0` | Font size |

## Versioning and releases

Versions follow [Semantic Versioning](https://semver.org). Changes are recorded in [CHANGELOG.md](CHANGELOG.md).

To release: add a `## [X.Y.Z] - YYYY-MM-DD` section to the changelog, commit, then run `./release.sh X.Y.Z`. Keep the feature list in `page/build_page.py` up to date; the [web page](https://tomstercz.github.io/tomster-commander/) rebuilds on every push to `main`.
