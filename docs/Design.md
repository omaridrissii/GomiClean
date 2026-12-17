# GomiClean design and safety

## Clean-room approach

GomiClean is an independent implementation. Public MacPaw guides describe [scan and review](https://macpaw.com/support/cleanmymac/knowledgebase/smart-care), [app management](https://macpaw.com/support/cleanmymac/knowledgebase/my-tools) and [large file discovery](https://macpaw.com/support/cleanmymac/knowledgebase/free-up-more-space). These describe user-visible workflows. We made our own choices for the code, visuals, selection rules and architecture.

## Scan boundaries

Apple’s [file system guide](https://developer.apple.com/library/archive/documentation/FileManagement/Conceptual/FileSystemProgrammingGuide/MacOSXDirectories/MacOSXDirectories.html) explains Library conventions. Location alone cannot establish that a file is disposable. See the [scope and age thresholds](../README.md#smart-scan).

- Caches may require new downloads. Old logs can still help diagnose a problem.
- The system cache scan is limited to files owned by the current user. Shared files require manual review. Temporary files come from the private directory reported by Darwin, never a shared fallback.
- Smart Scan leaves Application Support, Containers and Group Containers alone. These may contain projects or [shared data](https://developer.apple.com/documentation/xcode/configuring-app-groups).
- The large file stage checks Downloads. The separate tool accepts a personal subfolder. Check synced copies before moving an original.
- GomiClean avoids other users’ files, system components, backups and privileged cleanup. A partial scan may indicate an inaccessible folder or a scan limit. Check [Privacy & Security](https://support.apple.com/guide/mac-help/mchl211c911f/mac) before considering Full Disk Access. Keep System Integrity Protection enabled.

## Applications and leftovers

Quit the app first. [Apple recommends the vendor’s uninstaller](https://support.apple.com/en-us/102610) when available, particularly for login items and extensions.

For standalone apps, GomiClean validates the [bundle identifier](https://developer.apple.com/documentation/bundleresources/information-property-list/cfbundleidentifier) and looks for exact matches. For example, an app with ID `org.example.Note` may own `org.example.Note.plist`. The app does not automatically own `org.example.NoteSync.plist`. If moving the app fails, related files stay in place.

Smart Scan separately compares old preference names with the app inventory, running apps and Launch Services registrations. It checks again before moving selected leftovers. An unregistered app or a copy on an offline drive may still need the preferences. These files always require individual selection.

## Confirmation and recovery

The six stages run sequentially outside the main actor. Each stage reports its start and sends cumulative progress at most eight times per second thereafter. The ring tracks stages, not remaining time. SwiftUI handles transitions while Core Animation composites the moving arcs. The scanner never waits for animations.

**Clean Now** confirms the exact selection. The engine rechecks file identity and metadata, using descriptors with `O_NOFOLLOW_ANY`. For bundles and related directories it also fingerprints descendant metadata with SHA-256 without following internal links. A race remains between validation and the path-based [Trash operation](https://developer.apple.com/documentation/foundation/filemanager/trashitem(at:resultingitemurl:)). A batch is not atomic. If one item fails after another succeeds, review the activity log and restore items from Trash as needed.

Only successful moves count toward the final total. [APFS clones](https://developer.apple.com/documentation/foundation/urlresourcevalues/maysharefilecontent) can share blocks, so actual space reclaimed may vary.

## Monitoring

The dashboard samples only while active, following Apple’s [energy efficiency guidance](https://developer.apple.com/library/archive/documentation/Performance/Conceptual/power_efficiency_guidelines_osx/BestPractices.html).

| Reading | Calculation |
| --- | --- |
| CPU | Non-idle time between two [Mach tick samples](https://github.com/apple-oss-distributions/xnu/blob/main/osfmk/mach/host_info.h). The first reading sets a baseline. |
| Memory | Estimated non-purgeable anonymous pages plus wired and compressor pages, multiplied by page size and capped at physical RAM. [VM statistics](https://github.com/apple-oss-distributions/xnu/blob/main/osfmk/mach/vm_statistics.h) differ from memory pressure. |
| Storage | [Available capacity](https://developer.apple.com/documentation/foundation/urlresourcevalues/volumeavailablecapacity) of the home volume. |
| Battery | Charge level and charging status from [IOKit](https://developer.apple.com/documentation/iokit/1523839-iopscopypowersourcesinfo) when available. |

## Version 0.2.0 verification

On Apple Silicon with macOS 27.2.1 and Swift 6.4.2, 17 XCTest cases and 12 Swift Testing cases passed in both Debug and Release. A separate local performance harness used an optimized build, a 1070 × 744 SwiftUI window and an active scene. After two warm-up runs, six runs per mode alternated between normal motion and disabled animations via SwiftUI environment and transactions.

| Measurement | Animated | Motion disabled |
| --- | ---: | ---: |
| Median time to summary | 478.5 ms | 474.9 ms |
| 99th percentile interval of an 8 ms main-thread test timer | 16.6 ms | 36.0 ms |

The benchmark distributed 24,000 synthetic 1 KiB files evenly across user caches, shared caches, logs, temporary files and Downloads. Every fourth file was about 52 days old. Each run found 4,800 candidates and suggested 3,600. The harness also checked five simulated moves, completion totals and cancellation.

The timer measures main-thread availability rather than FPS. Results exclude a real app inventory, system permission prompts and remote volumes. Intel and macOS 14 were not directly tested.

## Version 0.1.0 baseline

[REA](https://github.com/morluto/rea) inspected only GomiClean’s original plist and confirmed its bundle ID, version, icon reference and macOS 14 deployment target. The original plist SHA-256 was `22b920be000a7bd9113e590a02f869e183a3694065017ba2951b67bd50906222`. REA is not required to build or run GomiClean.

The first version passed 21 tests in Debug and Release. A separate local test moved one synthetic file to the macOS Trash, restored it, verified the contents and checked both log entries. Three inactive-window readings reported 103648, 103392 and 103280 KiB of RSS and 0.0% CPU. RSS includes shared pages. These readings do not measure scanning peaks or battery impact.

## Version 0.3.0

- If the visible two-level inventory has missing required roots, links, unreadable packages or invalid identifiers, skip possible orphan preferences and report a partial scan. An absent optional user Applications folder is allowed. Check helper IDs and refresh the inventory before each selected preference and each related item after uninstall.
- A preview is single-use. Reject duplicate identities and compare ancestor identities before moving. Keep the final descriptor open through the path-based operation. The race described above still applies. A journal writer checks identity, size and private permissions throughout a batch. A failed outcome write stops subsequent moves and reports the partial result.
- The menu, dashboard and desktop panel share a sampler. Nearby requests reuse samples. The panel requests updates every eight seconds when visible after establishing a baseline. No login item or scheduled scan is installed.
- The sandboxed extension compiles only the card, metric sampler and WidgetKit provider. It has no access to the app journal or scan state. It requests a [new timeline](https://developer.apple.com/documentation/widgetkit/keeping-a-widget-up-to-date/) after 30 minutes. WidgetKit may delay this. Only the extension uses App Sandbox. Sandboxing the main utility would require redesigning access to application folders and user Library locations.
- Local signing defaults to ad hoc. The optional SIGNING_IDENTITY environment variable selects a local signing identity for both targets. Neither mode performs notarization. Test signed builds on a separate Mac before distributing them.
