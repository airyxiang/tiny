# DevBox architecture

The repository contains two macOS apps. Each has its own entry point, build process and test suite.

## Python

[main.py](../python/src/main.py) creates the Qt application and connects the clipboard manager, services and main window. Under [src](../python/src/), `app` contains constants, `configuration` contains shortcut defaults, `core` contains services and persistence, and `ui` contains PyQt6 widgets. The [translation helper](../python/native/translation_helper.swift) is compiled by py2app for the Python app.

## Tiny (Swift)

[DevBoxApp.swift](../swift/Sources/DevBox/App/DevBoxApp.swift) initializes the database, application state, menu and hotkey. WindowController hosts SwiftUI in an AppKit panel. AppState coordinates history and selection. CalculatorModel and LanguageToolsModel manage their own feature state. The [Swift package](../swift/Package.swift) uses CSQLite to access the system SQLite library.

## Shared resources and data

Python uses [logo.png](../assets/images/logo.png). Tiny uses [tiny_logo.png](../swift/Resources/tiny_logo.png) for its menu bar icon and generates its application icon during packaging.

Both apps default to `~/Library/Application Support/DevBox/devbox.db`. Set `CLIP_PANEL_DB_PATH` for an explicit database file or `CLIP_PANEL_DATA_DIR` for a separate data directory. The file path takes precedence.
