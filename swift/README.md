# DevBox Swift

Native macOS migration of the DevBox clipboard panel. The original Python/PyQt
application remains in the repository and is not modified by this target.

## Source layout

Start with [DevBoxApp.swift](Sources/DevBox/App/DevBoxApp.swift) for application startup
and [MainView.swift](Sources/DevBox/App/MainView.swift) for the panel layout.
The folders below belong to the same DevBox target.

| Folder | What belongs here |
| --- | --- |
| [App](Sources/DevBox/App/) | Startup, main layout, shared state and its feature extensions |
| [Features](Sources/DevBox/Features/) | Views, state and logic used by a single feature |
| [Models](Sources/DevBox/Models/) | Data types shared across features |
| [Persistence](Sources/DevBox/Persistence/) | SQLite access and storage adapters |
| [Platform](Sources/DevBox/Platform/) | macOS windows, global shortcuts, clipboard monitoring and external apps |
| [Services](Sources/DevBox/Services/) | OCR, translation and encryption compatibility |
| [Shared](Sources/DevBox/Shared/) | Reusable views, styles and utility functions |

For example, [LanguageTools](Sources/DevBox/Features/LanguageTools/) contains the
translation and OCR panel and its model. Its database adapter lives in
[Persistence](Sources/DevBox/Persistence/DatabaseImageTextStore.swift).
Find the corresponding tests in [Features/LanguageTools](Tests/DevBoxTests/Features/LanguageTools/).

## Build

```sh
cd swift
swift test
./build_app.sh
open DevBox.app
```

The app targets macOS 15+, uses AppKit for the floating panel and paste focus
handoff, SwiftUI for the application UI, and the system SQLite library. It
reads the same `devbox.db` location and preserves the existing table names and
content type values.

The first release focuses on the shared core workflow: clipboard capture,
deduplication, filtering/search, copy/paste, favorites, settings, TOTP, JSON
tools, native panel behavior, and the macOS menu bar item. Vision OCR and Apple
Translation are wired as native service entry points for the next UI pass.
