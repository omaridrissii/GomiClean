# Contributing to GomiClean

Report your macOS version, architecture, expected behavior and reproduction steps. Use fictional paths and remove private information from logs and screenshots.

Open `Package.swift` in Xcode. Use Swift 6, macOS 14 or later and English for the UI, code comments and documentation.

## Source map

| Location | Responsibility |
| --- | --- |
| [GomiClean](Sources/GomiClean) | SwiftUI navigation, state, selection and confirmation |
| [SmartScan](Sources/GomiCleanCore/SmartScan.swift) | Sequential stages, progress, metrics and partial results |
| [ScanPolicy](Sources/GomiCleanCore/ScanPolicy.swift) | Suggestions and possible orphan checks |
| [SmartPlan](Sources/GomiCleanCore/SmartPlan.swift) | Groups, selection and byte counts |
| [ScanMotion](Sources/GomiClean/ScanMotion.swift) | Progress ring, counters and completion |
| [Scanner](Sources/GomiCleanCore/Scanner.swift) | Read-only discovery, filters and limits |
| [AppCatalog](Sources/GomiCleanCore/AppCatalog.swift) | Bundle inventory and related files |
| [Inspection](Sources/GomiCleanCore/Inspection.swift) | File identity and directory metadata fingerprints |
| [Trash and Journal](Sources/GomiCleanCore/Trash.swift) | Revalidation, logging and moves |
| [Metrics](Sources/GomiCleanCore/Metrics.swift) | On-demand system readings |

## Before opening a pull request

```bash
swift test
swift test -c release
./Scripts/build.sh
open dist/GomiClean.app
```

- Use unique temporary fixtures, simulated processes and an injected mover. Automated tests must leave personal files and the real Trash untouched.
- Cover included and excluded files, symbolic links, changed previews and missing confirmation for new scan rules.
- Keep automatic selection limited to tested suggestions. Preserve empty initial selections in manual tools, explicit confirmation, path checks and Trash-only moves. Flag changes to permissions or stored data.
- Check light and dark appearances, minimum window size, keyboard access, Reduce Motion, cancellation and errors. Use sample data in screenshots.
- Report hardware, build, duration, workload and method for performance claims.

Describe the problem, changes, tests and remaining limitations. Include only original work or material compatible with the [MIT license](LICENSE).
