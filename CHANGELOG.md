# Changelog

One list of what is new or different in each version. Versions follow [Semantic Versioning](https://semver.org).

## [Unreleased]

## [0.5.35] - 2027-01-02 21:06

- After Shift+F8, Enter confirms the permanent delete

## [0.5.34] - 2026-12-29 19:29

- The drive menu (⌘F1 / ⌘F2) opens with the top drive highlighted

## [0.5.33] - 2026-12-28 12:19

- Names and previews pop up only after you move the mouse, not when the keyboard or scrolling moves rows under it
- They wait half a second before showing

## [0.5.32] - 2026-12-28 04:50

- The app is about 10 MB smaller: the unused Intel half of the NTFS writing support is left out

## [0.5.31] - 2026-12-28 04:42

- Renaming to a name that already exists now asks whether to replace it; the old one goes to the Trash
- Changing only the capitals in a name now works

## [0.5.30] - 2026-12-28 04:04

- Long folder names use the empty Ext column too, so less of them is cut off

## [0.5.29] - 2026-12-28 04:00

- Messages float over the panels for a moment; the window no longer jumps up and down when one appears under the buttons

## [0.5.28] - 2026-12-28 03:52

- Click a file, then Shift-click another to select it, the first one and everything in between

## [0.5.27] - 2026-12-23 07:01

- Each panel remembers its sort order after the app is closed and reopened

## [0.5.26] - 2026-12-23 01:11

- Right-click menu has Share…, the Mac share sheet for the selected files

## [0.5.25] - 2026-12-23 00:40

- The queue pop-up shows the last finished job for its second before fading, instead of an empty queue

## [0.5.24] - 2026-12-23 00:38

- Sorting by a column puts the cursor and the view back at the top

## [0.5.23] - 2026-12-23 00:37

- Permanent delete (Shift+F8) can be confirmed with Enter straight away

## [0.5.22] - 2026-12-22 22:37

- The queue pop-up that opens by itself now goes after one second, fading away

## [0.5.21] - 2026-12-22 22:36

- The queue shows only what is running or waiting (and jobs that failed, until you clear them); finished and cancelled jobs go to the log

## [0.5.20] - 2026-12-22 22:35

- Dragging files over a folder lights that folder up; letting go puts the files into it (copied, or moved while Shift is held), in either panel

## [0.5.19] - 2026-12-22 22:33

- The name in the "New folder" and "Select special" prompts is already selected, so typing replaces it completely

## [0.5.18] - 2026-12-22 22:16

- In the extra windows (Find, Disk Analyzer, the viewer and editor, the iPhone report) the top-row keys work as usual, such as brightness and volume, instead of acting as F-keys

## [0.5.17] - 2026-12-22 20:16

- F3 shows the file under the cursor in its own window: as text, as a hex dump (any file, in pages of 256 KB) or, for pictures, as the picture; Esc or F3 closes it
- F4 edits a plain-text file in its own window (⌘S saves, UTF-8 or Windows-1250, asks before closing with unsaved changes)
- "F3 View" and "F4 Edit" buttons in the bottom bar

## [0.5.16] - 2026-12-22 20:14

- Drag files from one panel and drop them on the other: they are copied, or moved while Shift is held (files dropped from Finder work the same way)
- ⌘F1 / ⌘F2 always opens the drive menu with a drive already selected (the one the other panel is on), so ⌘F2 and Return is enough

## [0.5.15] - 2026-12-22 20:12

- The panels refresh when you switch back to the app, and while it is active a folder that changed is re-read within 10 seconds (a full re-read at least once a minute); nothing runs while the app is in the background

## [0.5.14] - 2026-12-22 20:10

- ⌘F1 / ⌘F2 opens the drive menu on the drive the other panel is on, so ⌘F1 and Return puts a panel on the same drive and folder as the other one
- A click anywhere outside the name being edited closes the rename field and keeps the name
- Both panels re-read their folder quietly once a minute, so changes made elsewhere show up by themselves

## [0.5.13] - 2026-12-20 18:40

- A drive that cannot be read (unplugged or a dead connection) is no longer shown with an error: the panel goes back to the computer's drive

## [0.5.12] - 2026-12-18 23:40

- A "⇧F8 Delete forever" button in the bottom bar

## [0.5.11] - 2026-12-18 23:30

- The queue pop-up that opens by itself closes again after two seconds (it stays while the pointer is on it, and comes back if something fails)

## [0.5.10] - 2026-12-18 23:26

- An eye button on the top bar shows or hides hidden files and folders; it turns blue while they are shown

## [0.5.9] - 2026-12-18 23:25

- ⇧F8 (or right-click "Delete Permanently…") deletes without the Trash, after asking; useful on drives that have none
- F8 on a drive without a Trash (such as NTFS) says the files will be deleted permanently, and does so once you confirm

## [0.5.8] - 2026-12-18 23:06

iPhone live browsing by OpenAI Codex (build 31).

- Show the full list of iPhone filenames first. Fetch details for visible rows in small batches and finish the folder when sorting by date or size.
- Keep the read-only iPhone pane in place after copies. Prioritize hover previews between batches.
- Probe JPEG and HEIC previews progressively and reuse verified bytes on fallback. Other drives keep their existing previews.
- Add an optional second AFC connection for metadata and report queue time, throughput, row latency and preview reuse. No companion app or persistent index.

## [0.5.7] - 2026-12-18 22:49

iPhone Wi-Fi diagnostic build by OpenAI Codex (build 30).

- Load the current folder live, show early rows and progress, and flag incomplete results. No photo catalogue or background indexing.
- Try embedded thumbnails on hover, cancel abandoned requests and remove temporary previews.
- Check idle connections while browsing, track device changes during transfers and retry interrupted operations. Resume a copy only after verifying the source and seek position.
- Open iPhone Diagnostics from the app menu to test the link, toggle idle checks or copy a timestamped report. Reports stay in memory and exclude filenames and device identifiers.

## [0.5.6] - 2026-12-18 22:12

- Free space and drive size are always written next to the usage bar, in a shorter form when the window is narrow
- "Export video" on the travel map opens a "Saving video" pop-up: choose where to save, watch it being saved, and you are back on the map

## [0.5.5] - 2026-12-18 21:08

- The free space of a drive stays visible next to the "+ iPhone" button
- The iPhone drive no longer disappears when the phone dozes off, and reconnects by itself

## [0.5.4] - 2026-12-18 21:03

- A "+ iPhone" button in the drive bar explains how to make your iPhone appear

## [0.5.3] - 2026-12-18 20:59

- A smaller pen for NTFS drives: green when writing is on, grey when the drive is read-only

## [0.5.2] - 2026-12-18 20:47

- A thicker, shorter pen for NTFS drives

## [0.5.1] - 2026-12-18 20:35

- Maintenance release

## [0.5.0] - 2026-12-18 20:34

- Maintenance release

## [0.4.0] - 2026-12-18 15:10

- Your iPhone appears as a drive over Wi-Fi or cable: browse the camera roll, hover to see photos, copy them off with F5 (read-only)

## [0.3.11] - 2026-12-18 14:44

- Everything needed to write to NTFS drives now travels inside the app: nothing to download or install

## [0.3.10] - 2026-12-18 14:42

- Enabling writing on NTFS drives is built into the app: no separate script needed, and it says what to install if the driver is missing

## [0.3.9] - 2026-12-18 14:05

- Hover previews of pictures and videos always stay inside the Commander window, shrinking if the window is small; the same for the travel map's pictures
- Travel map: up to 60 pictures on hover instead of 36

## [0.3.8] - 2026-12-18 13:54

- Every window (main, search, disk analyzer, travel map) remembers its size and position, also after quitting

## [0.3.7] - 2026-12-18 13:46

- Travel map keeps the whole route: no more merging within 25 km; positions are rounded to about 1 km
- Flights are recognised by distance and time, drawn as arcs, and counted with the kilometres flown

## [0.3.6] - 2026-12-18 13:41

- The travel map button at the top looks like the other round buttons again
- "Draw map" is a Commander button with a soft blue surface

## [0.3.5] - 2026-12-18 13:40

- Travel map reads folders and shows hover pictures faster
- During playback the time axis shows where you are, with the date
- The search button now leads the selection buttons at the top
- A colourful globe for the travel map, and a clearer button for drawing it
- The NTFS writing pen is a plain pencil: amber when writing is on, faded when the drive is read-only
- Release notes show the time of each version
- "Export video" saves the playback, with your current filters, as an MP4; you then pick the folder in a Commander-style list

## [0.3.4] - 2026-12-18 13:32

- Travel map: the pictures on hover hang freely over the map in thin black frames, without a box around them

## [0.3.3] - 2026-12-18 13:31

- Travel map wears the Commander's look: light map, grey panels, blue accents
- Its folder is chosen in a Commander-style list that starts where you are, with the same keys as the panels
- Resting the pointer on a point of the map shows photos taken there, loaded as you look

## [0.3.2] - 2026-12-18 13:28

- Two-column view: files run top to bottom and continue to the right; the list scrolls sideways only, and the arrow keys move in the direction they point

## [0.3.1] - 2026-12-18 13:22

- Select all, Deselect all and Select special are now round buttons at the top

## [0.3.0] - 2026-12-18 13:21

- Travel map: a globe button asks for a folder and draws the journeys in its photos and videos on a world map, with years, a time slider and playback
- A pen next to an NTFS drive enables writing on it
- "Select all" and "Deselect all" are now two separate buttons, next to "Select special"

## [0.2.7] - 2026-12-18 13:15

- Disk analyzer: you pick a drive first, the internal disk or an external one, and can go up only as far as the top of that drive
- Disk analyzer: the totals by file type are compact, with size and share under each name
- Disk analyzer: more room for the list of biggest files

## [0.2.6] - 2026-12-18 13:05

- The disk analyzer now looks like the main window: blue title bar, grey background, same font, buttons and rounded boxes

## [0.2.5] - 2026-12-18 13:03

- The queue button has a single circle line, also while a job is running

## [0.2.1] - 2026-12-18 12:58

- The two sides are now called panels everywhere, in buttons, menus and tips

## [0.2.0] - 2026-12-18 12:56

- "Select all / Deselect all" and "Select special" buttons
- Right-click "Play in VLC" for one or many videos, music files or folders
- ZIP, RAR, ARJ, 7z and TAR archives open like folders; F5 unpacks the selected items into the other panel. Split archives are read as one; password-protected ZIP and ARJ ask for the password
- Search and "Select special" start with `*.*`, which means everything
- The queue button is drawn at the same size as the other top buttons
- Less empty space below the bottom buttons
- The search window now looks like the main window: blue title bar, grey background, same font and buttons
- The example text in the search field shows its `*` characters

## [0.1.0] - 2026-12-18 10:25

- Two-panel file browser with drive bar and editable folder shortcuts
- Copy, move, new folder, rename and delete, with a job queue and action log
- File search and disk analyzer
- Image and video hover previews
- Guided setup for Accessibility and Full Disk Access
