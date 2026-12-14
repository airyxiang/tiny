# DevBox

A lightweight macOS developer panel built with Python + PyQt6. At its core it is
a clipboard manager that lives in the menu bar and is summoned with a global
hotkey, with a few extra developer tools bundled in.

## Features

- Automatically keeps the most recent unique clipboard records (default 100)
- Supports text, images, URLs and file paths
- Search, pin and tag/favorite clipboard entries
- Built-in TOTP / 2FA code generator (auto-refreshes every 30s)
- Text comparison with inline diff highlighting and JSON pretty-printing
- On-demand local Chinese/English translation and Apple Vision screenshot OCR
- Sensitive-content detection that hides matching entries in the panel
- Calculator, minimal mode and a draggable frameless floating panel
- Global hotkey to show/hide the panel (default `ctrl+alt+cmd+i`)

## Requirements

- macOS 15 or later
- Python 3.8+
- PyQt6

Run the following commands from the `python/` directory.

## Install dependencies

```bash
pip install -r requirements.txt
```

## Run in development

```bash
python src/main.py
```

> On first launch macOS will ask for **Accessibility** (and possibly **Input
> Monitoring**) permissions so the global hotkey can work:
> System Settings → Privacy & Security → Accessibility.

## Build the macOS app

```bash
# Build DevBox.app with py2app
python setup.py py2app
```

The bundled app is written to `dist/DevBox.app`. Move it to `/Applications`, then
`start.sh` can be used to launch it.

## Data location

Application data (clipboard history, favorites, 2FA secrets, settings) is stored
in a SQLite database:

- macOS: `~/Library/Application Support/DevBox/devbox.db`

You can override the location with environment variables:

- `CLIP_PANEL_DB_PATH` — full path to the database file
- `CLIP_PANEL_DATA_DIR` — directory that holds `devbox.db`

Databases from older builds (the previous `clip-panel` directory or an
`instance/devbox.db`) are migrated automatically on first launch.

## Tests

```bash
pip install -r requirements-dev.txt
QT_QPA_PLATFORM=offscreen python -m pytest
```
