"""Design tokens: a single source of truth for the panel's visual language.

Centralizing color / radius / spacing / type makes the visual hierarchy
consistent and easy to tune. Prefer referencing these over hard-coding values
in new styles. Existing QSS blobs in ``styles.py`` are being migrated onto these
incrementally.
"""

# --- Color -----------------------------------------------------------------
ACCENT = "#0A84FF"
ACCENT_SELECTED = "rgba(10, 132, 255, 0.70)"

PANEL_BG = "rgba(28, 28, 30, 0.96)"
SURFACE = "rgba(255, 255, 255, 0.06)"
SURFACE_HOVER = "rgba(255, 255, 255, 0.12)"
BORDER = "rgba(255, 255, 255, 0.14)"

TEXT_PRIMARY = "rgba(255, 255, 255, 0.92)"
TEXT_SECONDARY = "rgba(255, 255, 255, 0.55)"
TEXT_MUTED = "rgba(255, 255, 255, 0.40)"
MONO_GREEN = "rgba(170, 255, 170, 0.95)"

# --- Radius (px) -----------------------------------------------------------
RADIUS_SM = 6
RADIUS_MD = 10
RADIUS_LG = 14

# --- Spacing (px) ----------------------------------------------------------
SPACE_XS = 4
SPACE_SM = 8
SPACE_MD = 12

# --- Type ------------------------------------------------------------------
FONT_MONO = "Menlo, monospace"
