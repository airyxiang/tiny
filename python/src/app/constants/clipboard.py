"""Clipboard content contract constants."""

CONTENT_TYPE_TEXT = "text"
CONTENT_TYPE_IMAGE = "image"
CONTENT_TYPE_URL = "url"
CONTENT_TYPE_FILE = "file-promise"

SENSITIVE_TEXT_CONTENT_TYPES = frozenset(
    {
        CONTENT_TYPE_TEXT,
        CONTENT_TYPE_URL,
        CONTENT_TYPE_FILE,
    }
)
