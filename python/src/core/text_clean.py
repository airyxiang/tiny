"""Small, shared text-cleanup helpers used by the panel and the editor."""
from __future__ import annotations


def normalize_whitespace(text: str) -> str:
    """Trim trailing spaces per line and collapse blank-line runs.

    Intra-line spacing is preserved so code indentation is not damaged. Leading
    and trailing blank lines are removed.
    """
    out: list[str] = []
    prev_blank = False
    for line in text.splitlines():
        stripped = line.rstrip()
        if stripped == "":
            if prev_blank:
                continue
            prev_blank = True
        else:
            prev_blank = False
        out.append(stripped)
    return "\n".join(out).strip()
