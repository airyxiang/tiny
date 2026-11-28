import base64
import threading
from datetime import datetime

from PyQt6.QtCore import QBuffer, QIODevice
from PyQt6.QtGui import QColor, QImage
from PyQt6.QtTest import QTest
from PyQt6.QtWidgets import QApplication

from core.database.models import ImageTextExtraction
from core.services.ocr import OCRResult
from core.services.translation import TranslationResult
from ui.language_tools import LanguageToolsWidget


class _Manager:
    def __init__(self, cached=None):
        self.cached = cached
        self.saved = []

    def get_image_text_extraction(self, _content_hash):
        return self.cached

    def save_image_text_extraction(self, extraction):
        self.saved.append(extraction)


class _TranslationService:
    def __init__(self):
        self.calls = []

    def translate(self, **kwargs):
        self.calls.append(kwargs)
        return TranslationResult(status="ok", text="translated", error="")


class _OCRService:
    def __init__(self):
        self.calls = []

    def recognize_png(self, png_bytes):
        self.calls.append(png_bytes)
        return OCRResult(
            text="recognized text",
            engine="apple-vision",
            engine_version="revision-3",
        )


class _BlockingTranslationService:
    def __init__(self):
        self.started = threading.Event()
        self.cancelled = threading.Event()

    def translate(self, **kwargs):
        cancel_event = kwargs["cancel_event"]
        self.started.set()
        if cancel_event.wait(2):
            self.cancelled.set()
        return TranslationResult(status="cancelled", text="", error="")


def _image_payload() -> str:
    image = QImage(80, 40, QImage.Format.Format_RGBA8888)
    image.fill(QColor("white"))
    buffer = QBuffer()
    assert buffer.open(QIODevice.OpenModeFlag.WriteOnly)
    assert image.save(buffer, "PNG")
    return base64.b64encode(bytes(buffer.data())).decode("ascii")


def _wait_until(predicate, attempts=100):
    for _ in range(attempts):
        QApplication.processEvents()
        if predicate():
            return
        QTest.qWait(10)
    raise AssertionError("condition was not reached")


def test_translation_only_runs_when_group_and_section_are_visible():
    app = QApplication.instance() or QApplication([])
    translation = _TranslationService()
    widget = LanguageToolsWidget(
        translation_service=translation,
        ocr_service=_OCRService(),
    )
    widget.resize(420, 420)
    widget.show()

    try:
        widget.set_source(
            "你好世界",
            "text",
            item_id=1,
            content_hash="text-hash",
        )
        QTest.qWait(30)
        assert translation.calls == []

        widget.group_toggle.click()
        QTest.qWait(30)
        assert translation.calls == []

        widget.translation_section.toggle_button.click()
        _wait_until(lambda: len(translation.calls) == 1)
        _wait_until(
            lambda: widget.translation_section.result_display.toPlainText()
            == "translated"
        )
        assert translation.calls[0]["source_language"] == "zh-Hans"
        assert translation.calls[0]["target_language"] == "en"
    finally:
        widget.close()
        assert app is not None


def test_ocr_reuses_persisted_result_without_running_vision():
    app = QApplication.instance() or QApplication([])
    cached = ImageTextExtraction(
        content_hash="image-hash",
        text="cached text",
        engine="apple-vision",
        engine_version="revision-3",
        updated_at=datetime.now(),
    )
    manager = _Manager(cached=cached)
    ocr = _OCRService()
    widget = LanguageToolsWidget(
        clipboard_manager=manager,
        translation_service=_TranslationService(),
        ocr_service=ocr,
    )
    widget.resize(420, 420)
    widget.show()

    try:
        widget.set_source(
            _image_payload(),
            "image",
            item_id=2,
            content_hash="image-hash",
        )
        widget.group_toggle.click()
        widget.ocr_section.toggle_button.click()
        QApplication.processEvents()

        assert ocr.calls == []
        assert widget.ocr_section.result_display.toPlainText() == "cached text"
        assert widget.ocr_section.status_label.text() == "已读取本地识别结果"
        assert app is not None
    finally:
        widget.close()


def test_ocr_persists_successful_result_by_content_hash():
    app = QApplication.instance() or QApplication([])
    manager = _Manager()
    ocr = _OCRService()
    widget = LanguageToolsWidget(
        clipboard_manager=manager,
        translation_service=_TranslationService(),
        ocr_service=ocr,
    )
    widget.resize(420, 420)
    widget.show()

    try:
        widget.set_source(
            _image_payload(),
            "image",
            item_id=3,
            content_hash="new-image-hash",
        )
        widget.group_toggle.click()
        widget.ocr_section.toggle_button.click()

        _wait_until(lambda: len(manager.saved) == 1)
        assert len(ocr.calls) == 1
        assert manager.saved[0].content_hash == "new-image-hash"
        assert manager.saved[0].text == "recognized text"
        assert app is not None
    finally:
        widget.close()


def test_collapsing_group_cancels_active_translation():
    app = QApplication.instance() or QApplication([])
    translation = _BlockingTranslationService()
    widget = LanguageToolsWidget(
        translation_service=translation,
        ocr_service=_OCRService(),
    )
    widget.resize(420, 420)
    widget.show()

    try:
        widget.set_source(
            "hello world",
            "text",
            item_id=4,
            content_hash="text-hash",
        )
        widget.group_toggle.click()
        widget.translation_section.toggle_button.click()
        _wait_until(translation.started.is_set)

        widget.group_toggle.click()

        _wait_until(translation.cancelled.is_set)
        assert app is not None
    finally:
        widget.close()


def test_stale_translation_result_is_ignored_after_direction_swap():
    app = QApplication.instance() or QApplication([])
    translation = _TranslationService()
    widget = LanguageToolsWidget(
        translation_service=translation,
        ocr_service=_OCRService(),
    )
    widget.resize(420, 420)
    widget.show()

    try:
        widget.set_source(
            "hello world",
            "text",
            item_id=5,
            content_hash="text-hash",
        )
        widget.group_toggle.click()
        widget.translation_section.toggle_button.click()
        _wait_until(
            lambda: widget.translation_section.result_display.toPlainText()
            == "translated"
        )
        old_token = widget._task_tokens["translation"]
        assert translation.calls[0]["source_language"] == "en"
        assert translation.calls[0]["target_language"] == "zh-Hans"

        widget.translation_swap_button.click()
        _wait_until(lambda: len(translation.calls) == 2)
        assert widget._task_tokens["translation"] > old_token
        assert translation.calls[1]["source_language"] == "zh-Hans"
        assert translation.calls[1]["target_language"] == "en"
        widget._on_task_finished(
            "translation",
            old_token,
            TranslationResult(status="ok", text="stale", error=""),
        )

        assert widget.translation_section.result_display.toPlainText() != "stale"
        assert app is not None
    finally:
        widget.close()
