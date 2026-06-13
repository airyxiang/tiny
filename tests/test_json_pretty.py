from core.json_pretty import minify_json_tolerant, pretty_json_tolerant


def test_empty_input_is_passthrough():
    result = pretty_json_tolerant("   ")
    assert result.fully_parsed is False
    assert result.parsed_segments == 0


def test_valid_json_is_fully_parsed():
    result = pretty_json_tolerant('{"b":1,"a":2}')
    assert result.fully_parsed is True
    assert result.parsed_segments == 1
    assert result.failed_segments == 0
    assert "\n" in result.text


def test_unicode_is_preserved():
    result = pretty_json_tolerant('{"name":"\u4f60\u597d"}')
    assert "\u4f60\u597d" in result.text


def test_embedded_json_segment_is_extracted():
    text = 'log line {"k": "v"} trailing'
    result = pretty_json_tolerant(text)
    assert result.parsed_segments == 1
    assert '"k": "v"' in result.text


def test_unbalanced_segment_marked_unparsed():
    result = pretty_json_tolerant('prefix {"k": ')
    assert result.failed_segments == 1
    assert "<unparsed>" in result.text


def test_minify_compacts_valid_json():
    result = minify_json_tolerant('{\n  "a": 1,\n  "b": [1, 2]\n}')
    assert result.fully_parsed is True
    assert result.text == '{"a":1,"b":[1,2]}'


def test_minify_preserves_unicode_without_spaces():
    result = minify_json_tolerant('{"name": "\u4f60\u597d"}')
    assert result.text == '{"name":"\u4f60\u597d"}'


def test_minify_empty_input_passthrough():
    result = minify_json_tolerant("   ")
    assert result.parsed_segments == 0
