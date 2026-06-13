"""Tolerant JSON formatting (pretty-print / minify).

Tries strict json.loads first; on failure, scans the input for top-level
balanced JSON segments (objects or arrays), reformats those that parse, and
leaves anything else verbatim with a marker line.
"""
from __future__ import annotations

import json
from dataclasses import dataclass
from typing import Callable


@dataclass
class PrettyResult:
    text: str
    fully_parsed: bool
    parsed_segments: int
    failed_segments: int


def pretty_json_tolerant(text: str, indent: int = 2) -> PrettyResult:
    return _transform_json_tolerant(
        text, lambda parsed: json.dumps(parsed, indent=indent, ensure_ascii=False)
    )


def minify_json_tolerant(text: str) -> PrettyResult:
    return _transform_json_tolerant(
        text,
        lambda parsed: json.dumps(
            parsed, separators=(",", ":"), ensure_ascii=False
        ),
    )


def _transform_json_tolerant(
    text: str, dump: Callable[[object], str]
) -> PrettyResult:
    if not text or not text.strip():
        return PrettyResult(text=text, fully_parsed=False, parsed_segments=0, failed_segments=0)

    try:
        parsed = json.loads(text)
        return PrettyResult(
            text=dump(parsed),
            fully_parsed=True,
            parsed_segments=1,
            failed_segments=0,
        )
    except json.JSONDecodeError:
        pass

    out_parts: list[str] = []
    parsed_count = 0
    failed_count = 0
    pos = 0
    length = len(text)

    while pos < length:
        next_open = _find_next_open(text, pos)
        if next_open < 0:
            tail = text[pos:]
            if tail.strip():
                out_parts.append(tail)
            break

        if next_open > pos:
            prefix = text[pos:next_open]
            if prefix.strip():
                out_parts.append(prefix.rstrip("\n"))

        end = _scan_balanced(text, next_open)
        if end < 0:
            remainder = text[next_open:]
            if remainder.strip():
                out_parts.append("// <unparsed>")
                out_parts.append(remainder)
                failed_count += 1
            break

        segment = text[next_open:end]
        try:
            parsed = json.loads(segment)
            out_parts.append(dump(parsed))
            parsed_count += 1
        except json.JSONDecodeError:
            out_parts.append("// <unparsed>")
            out_parts.append(segment)
            failed_count += 1

        pos = end

    result_text = "\n".join(part for part in out_parts if part != "")
    fully = failed_count == 0 and parsed_count > 0
    return PrettyResult(
        text=result_text if result_text else text,
        fully_parsed=fully,
        parsed_segments=parsed_count,
        failed_segments=failed_count,
    )


def _find_next_open(text: str, start: int) -> int:
    for i in range(start, len(text)):
        ch = text[i]
        if ch == "{" or ch == "[":
            return i
    return -1


def _scan_balanced(text: str, start: int) -> int:
    """Return index just past the matching close bracket, or -1 if unbalanced.

    Tracks {} and [] depth while skipping over JSON string literals (handling
    backslash escapes). Does not validate JSON semantics — just bracket pairing.
    """
    if start >= len(text):
        return -1

    open_ch = text[start]
    if open_ch == "{":
        close_ch = "}"
    elif open_ch == "[":
        close_ch = "]"
    else:
        return -1

    depth = 0
    in_string = False
    escape = False
    i = start

    while i < len(text):
        ch = text[i]
        if in_string:
            if escape:
                escape = False
            elif ch == "\\":
                escape = True
            elif ch == '"':
                in_string = False
        else:
            if ch == '"':
                in_string = True
            elif ch == "{" or ch == "[":
                depth += 1
            elif ch == "}" or ch == "]":
                depth -= 1
                if depth == 0:
                    if ch != close_ch:
                        return -1
                    return i + 1
        i += 1

    return -1
