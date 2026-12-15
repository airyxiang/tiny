# Tiny for macOS

Tiny is the Swift version of the DevBox clipboard panel. Its executable is
`Tiny` and its bundle identifier is `com.airyxiang.tiny`. The Swift module
and test target retain the names `DevBox` and `DevBoxTests`.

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
open Tiny.app
```

The build script creates a locally signed `Tiny.app` in this directory. It
generates `Tiny.icns` from the upper-right dog in [tiny_logo.png](Resources/tiny_logo.png).
The menu bar uses the same artwork at 20 pt. The script does not install the app.

## Existing data

Tiny requires macOS 15 or later. It continues to use
`~/Library/Application Support/DevBox/` for `devbox.db` and `enc.key`, and
`DevBox` as the Keychain service name. No manual file move is needed.

The first release focuses on the shared core workflow: clipboard capture,
deduplication, filtering/search, copy/paste, favorites, settings, TOTP, JSON
tools, native panel behavior, and the macOS menu bar item. Vision OCR and Apple
Translation are wired as native service entry points for the next UI pass.
