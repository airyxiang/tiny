import threading

from core.services.translation import AppleTranslationService


def test_translation_service_exchanges_json_with_helper(tmp_path):
    helper = tmp_path / "translation-helper"
    helper.write_text(
        "#!/usr/bin/env python3\n"
        "import json, sys\n"
        "request = json.load(sys.stdin)\n"
        "assert request['operation'] == 'translate'\n"
        "json.dump({"
        "'requestId': request['requestId'], "
        "'status': 'ok', 'text': '你好', 'error': None}, sys.stdout)\n",
        encoding="utf-8",
    )
    helper.chmod(0o755)
    service = AppleTranslationService(helper_path=helper)

    result = service.translate(
        text="hello",
        source_language="en",
        target_language="zh-Hans",
        request_id=7,
        cancel_event=threading.Event(),
    )

    assert result.status == "ok"
    assert result.text == "你好"
    assert result.error == ""
