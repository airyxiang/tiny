"""Application setting keys and their defined defaults."""

SETTING_MAX_ITEMS = "max_items"
SETTING_SHOW_HOTKEY = "show_hotkey"
SETTING_ONBOARDING_SHOWN = "onboarding_shown"
SETTING_SENSITIVE_KEYWORDS = "sensitive_keywords"
SETTING_SENSITIVE_PANEL_HIDDEN = "sensitive_panel_hidden"
SETTING_SENSITIVE_INDICATOR_ENABLED = "sensitive_indicator_enabled"
SETTING_SENSITIVE_INDICATOR_CORNER = "sensitive_indicator_corner"
SETTING_PASTE_ON_ENTER = "paste_on_enter"
SETTING_SHIFT_ENTER_PLAIN = "shift_enter_plain"
SETTING_WINDOW_PINNED = "window_pinned"

DEFAULT_MAX_ITEMS = 100
DEFAULT_SENSITIVE_PANEL_HIDDEN = True
DEFAULT_SENSITIVE_INDICATOR_ENABLED = True
DEFAULT_SENSITIVE_CORNER = "bottom-right"
DEFAULT_PASTE_ON_ENTER = True
DEFAULT_SHIFT_ENTER_PLAIN = True
DEFAULT_WINDOW_PINNED = True

SENSITIVE_CORNERS = frozenset(
    {
        "top-left",
        "top-right",
        "bottom-left",
        "bottom-right",
    }
)

FEATURE_NAMES = ("calculator", "mfa", "favorites")
DEFAULT_FEATURE_FLAGS = {
    "calculator": False,
    "mfa": True,
    "favorites": True,
}
