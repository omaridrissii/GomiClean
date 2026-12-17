<p align="center"><img src="Resources/GomiClean.png" width="100" alt="GomiClean icon"></p>
<h1 align="center">GomiClean</h1>
<p align="center">Review what takes up space on your Mac and choose what goes to Trash.</p>
<p align="center">
  <img alt="macOS 14+" src="https://img.shields.io/badge/macOS-14%2B-252733">
  <img alt="Swift 6" src="https://img.shields.io/badge/Swift-6-F05138">
  <a href="LICENSE"><img alt="MIT license" src="https://img.shields.io/badge/license-MIT-4258DD"></a>
</p>

GomiClean is a native SwiftUI utility for macOS. Find old caches and logs, inspect large files, remove apps and review related files. Everything runs locally, with no accounts, telemetry, background services or third-party dependencies.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/Dashboard-dark.png">
  <img src="docs/Dashboard.png" alt="GomiClean dashboard showing Smart Scan, CPU, memory and free space">
</picture>

*Screenshots use sample data. [Light mode](docs/Dashboard.png) · [Dark mode](docs/Dashboard-dark.png)*

## Build and install

Use macOS 14 or later and Xcode with Swift 6 and its command line tools selected.

```bash
git clone https://github.com/omaridrissii/GomiClean.git
cd GomiClean
swift test
./Scripts/build.sh
open dist/GomiClean.app
```

To install, quit GomiClean and drag `dist/GomiClean.app` into Applications in Finder. The build script creates an app for your Mac’s architecture, generates the icon sizes and verifies an ad hoc signature. This build has no Developer ID signature or Apple notarization. Open `Package.swift` in Xcode to edit the source.

## Quick access and desktop widgets

- Click **sparkles** in the menu bar for CPU, estimated memory, storage and battery readings. Start a read-only scan with **⇧⌘R** or return to an existing review. **⌘0** opens the main window. Moving files always requires confirmation there.
- Open **Settings** with **⌘,** to hide the menu item or enable **Live Monitor**. Drag the monitor around the desktop. It pauses when fully covered. With either accessory enabled, closing the window keeps the app available. Use **⌘Q** to quit.
- For a snapshot that works independently of the app, launch the packaged app once, then Control-click the desktop, choose **Edit Widgets** and search for **GomiClean**. Choose small for free space or medium for memory and available battery information as well. Click to open GomiClean. The timestamp shows when readings were taken. macOS controls refresh times.
- The WidgetKit extension is bundled by the build script. If macOS omits a locally signed extension from the gallery, use Live Monitor. Running the Swift executable alone does not install a widget.

## Smart Scan

Click **Start Scan**. GomiClean checks caches, logs, temporary files, Downloads, possible leftovers and system performance in order. You can cancel this read-only scan. If a location is inaccessible or a scan limit is reached, review the partial scan warning.

![Smart Scan in progress](docs/Scan.png)

| Category | Scope | Selected by default |
| --- | --- | --- |
| App caches | Files in `~/Library/Caches` at least 7 days old | Eligible .cache, .tmp and .temp files |
| System caches | Files you own in `/Library/Caches` at least 7 days old | Never |
| Logs | Files in `~/Library/Logs` at least 30 days old | Eligible .log and .log.gz files |
| Temporary files | Your private temporary directory, at least 7 days old | Eligible .tmp and .temp files |
| Large Files | Files of 500 MB or more in `~/Downloads` | Never |
| Possible leftovers | Preference files at least 30 days old with no matching app found | Never |

Age refers to the last modification. Suggestions exclude files of 500 MB or more, ambiguous double extensions and paths with indicators of sensitive data. Metadata cannot guarantee that a file is disposable. Quit related apps and check your selection. Rebuilding caches may require downloads.

## Scan highlights

![Scan highlights with five review cards](docs/Highlights.png)

Review cleanup estimates, scan coverage, performance at scan time, possible leftover preferences and large downloads. Coverage reports scanner issues only. It cannot detect malware. Click **Review** to expand the corresponding groups or **Review All** to see every category. Card totals include unselected items.

## Space Map

![Space Map with folder sizes and a selected archive](docs/SpaceMap.png)

Choose a visible personal folder from **Space Map**. The map shows up to seven of the largest entries at the current level. The list includes every mapped entry at that level. Larger bubbles indicate larger logical sizes, with a minimum size for readability. Open folders to explore their contents. Only individual files can be selected. **Review Selection** lists all marked paths across folders before you confirm a move to Trash.

The map counts eligible nonempty files with the same exclusions as Large Files. Hidden items, packages, links, detected cloud items and inaccessible locations can make totals differ from Finder. A partial map indicates errors or a scan limit.

### Find Duplicates

With no files selected, choose **Find Duplicates** and confirm the comparison. GomiClean reads same-size files across the map locally, in chunks of at most 1 MiB, and groups matching SHA-256 digests. This optional step can take time and may cause synced files to download. No hashes are saved. The comparison sheet leaves at least one file per group unmarked. Verify originals, paths and metadata before confirming. Files may change or disappear after comparison. The map also permits independent manual selections.

## Review and clean

![Scan summary with separate totals for all candidates and selected files](docs/Summary.png)

1. Compare the total size of all candidates at the top with the size of your selection at the bottom.
2. Expand a category to inspect dates, sizes and paths. Use the magnifying glass to reveal an item in Finder. A category checkbox clears its selection or restores its suggestions. Manual items require individual selection.
3. Search by name or path, or switch between **All**, **Selected** and **Manual**. Filtering keeps your selection. If a filter hides selected files, **Clean Now** stays disabled until you reveal them.
4. **Suggested Only** restores the original suggestions. **Deselect All** clears every checkbox.
5. **Clean Now is the final confirmation.** It moves selected files to Trash, including those in collapsed categories. GomiClean skips changed items and records outcomes in **Activity Log**.

The final total includes only items actually moved. Restore files in Finder before emptying the Trash. GomiClean never empties it. Physical space reclaimed may differ from logical file sizes due to compression, sparse files and shared APFS blocks.

## Other tools

- **Mac Status** samples CPU and estimated memory use every three seconds after startup while the dashboard is active. Disk and battery readings refresh at most every 15 seconds.
- **Large Files** lets you select a personal subfolder and a threshold from 100 MB to 5 GB. It excludes Library, Applications and package contents. Changes in synced folders may affect other devices.
- **Applications** checks visible bundles in `/Applications` and `~/Applications` and one subfolder level. It blocks recognized Apple apps, running apps, GomiClean, invalid identifiers and detected duplicates.

Manual tools start with an empty selection and use a separate confirmation. Each scan root is limited to 250,000 entries or 5,000 results. App verification stops at 400,000 entries or 128 levels per bundle or folder.

### Before uninstalling

Choose **Review**, then select the app. Related items are optional. GomiClean looks for exact bundle ID matches in Caches, Logs, Preferences, Saved Application State and Application Support in your Library. **Selected folders move with all their contents, including projects and settings.** Inspect them in Finder and back up important documents.

Prefer the vendor’s uninstaller for extensions, services and special components. GomiClean leaves group containers, keychains and system components alone. It may miss inaccessible locations, different identifiers or copies installed elsewhere.

## Privacy and permissions

Start with ordinary permissions. Use **Permissions** to open System Settings if needed. Full Disk Access is optional and broad. GomiClean does not elevate privileges.

When upgrading from Tersivo, previous logs remain in `~/Library/Application Support/Tersivo/`. GomiClean starts a separate log and macOS may ask you to grant permissions again.

The private local log at `~/Library/Application Support/GomiClean/Operations.jsonl` stores dates, categories, confirmations and outcomes. New entries use random item labels by default. Turn off **Hide file paths in new log entries** to include full paths and error details. Older entries remain unchanged. It has no automatic rotation. The viewer reads up to 500 entries from the last 512 KiB. Keep the log private. If logging fails, moves stop.

[Design, safety and benchmarks](docs/Design.md) · [Contributing](CONTRIBUTING.md) · [Icon and prompt](docs/Icon.md) · [MIT license](LICENSE)
