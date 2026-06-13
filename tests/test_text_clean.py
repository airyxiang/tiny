from core.text_clean import normalize_whitespace


def test_trailing_spaces_and_blank_runs_collapsed():
    assert normalize_whitespace("a  \n\n\n\nb  ") == "a\n\nb"


def test_indentation_is_preserved():
    src = "def f():\n    x = 1\n    return x\n"
    assert normalize_whitespace(src) == "def f():\n    x = 1\n    return x"


def test_leading_and_trailing_blank_lines_removed():
    assert normalize_whitespace("\n\n  hello  \n\n") == "hello"


def test_clean_text_unchanged():
    src = "line1\nline2"
    assert normalize_whitespace(src) == src
