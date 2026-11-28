# DevBox Swift

Native macOS migration of the DevBox clipboard panel. The original Python/PyQt
application remains in the repository and is not modified by this target.

## Build

```sh
cd DevBox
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
