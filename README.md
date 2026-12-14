# DevBox

DevBox is a macOS clipboard manager and developer panel. This repository contains two independently built implementations.

| Implementation | Run from the repository root | Build and test instructions |
| --- | --- | --- |
| Swift, AppKit and SwiftUI | `swift run --package-path swift` | [Swift guide](swift/README.md) |
| Python and PyQt6 | `python python/src/main.py` | [Python guide](python/README.md) |

Both versions use the same [shared artwork](assets/images/) and default SQLite database. For development, set `CLIP_PANEL_DATA_DIR` to a separate directory before launching either app.

## Documentation

- [Architecture and source layout](docs/architecture.md)
- [Features and build requirements](docs/requirements.md)
- [Python development guide](docs/development-guide.md)
- [Design plans](docs/plans/)
