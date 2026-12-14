import subprocess
import tempfile
from pathlib import Path

from PyQt6.QtCore import Qt
from PyQt6.QtGui import QTextCursor
from PyQt6.QtWidgets import QApplication, QMessageBox

from ui.calculator import CalculatorWidget
from ui.styles import SCROLL_STYLE


def test_editor_toolbar_buttons_share_one_visual_system():
    app = QApplication.instance() or QApplication([])
    widget = CalculatorWidget()

    try:
        assert app is not None
        assert len(
            {
                button.styleSheet()
                for button in widget.editor_toolbar_buttons
            }
        ) == 1
        assert {
            button.height()
            for button in widget.editor_toolbar_buttons
        } == {22}
        assert {
            (button.width(), button.height())
            for button in widget.editor_icon_buttons
        } == {(26, 22)}
        assert widget.editor_lock_button.objectName() == "editorLockButton"
        assert widget.editor_lock_button.minimumWidth() > 26
        assert widget.external_open_button.minimumWidth() > 26
        assert all(
            button.text() or not button.icon().isNull()
            for button in widget.editor_toolbar_buttons
        )
    finally:
        widget.close()


def test_conversion_fields_are_grouped_and_collapsible():
    app = QApplication.instance() or QApplication([])
    widget = CalculatorWidget()

    try:
        assert app is not None
        assert {
            title: section.display_keys
            for title, section in widget.conversion_sections.items()
        } == {
            "进制转换": ("Binary", "Octal", "Decimal", "Hex", "Bytes"),
            "地址转换": ("Evm", "Tron", "TronHex"),
            "字符转码": (
                "AsciiCodes",
                "AsciiText",
                "UnicodeEscapes",
                "UnicodeText",
            ),
        }

        section = widget.conversion_sections["地址转换"]
        assert section.toggle_button.isChecked() is True
        assert section.content_widget.isHidden() is False
        assert section.toggle_button.arrowType() == Qt.ArrowType.DownArrow

        section.toggle_button.click()

        assert section.content_widget.isHidden() is True
        assert section.toggle_button.arrowType() == Qt.ArrowType.RightArrow

        section.toggle_button.click()

        assert section.content_widget.isHidden() is False
        assert section.toggle_button.arrowType() == Qt.ArrowType.DownArrow
    finally:
        widget.close()


def test_conversion_scrollbar_uses_shared_style():
    app = QApplication.instance() or QApplication([])
    widget = CalculatorWidget()

    try:
        assert app is not None
        assert widget.conversion_scroll.objectName() == "conversion_scroll"
        assert widget.conversion_scroll.styleSheet() == SCROLL_STYLE
        assert widget.conversion_scroll.verticalScrollBar().styleSheet() == (
            SCROLL_STYLE
        )
    finally:
        widget.close()


def test_conversion_result_double_click_copies_without_clipboard_signal(
    monkeypatch,
):
    app = QApplication.instance() or QApplication([])
    widget = CalculatorWidget()
    clipboard = QApplication.clipboard()
    clipboard.setText("before")
    app.processEvents()
    clipboard_changes = []
    clipboard.dataChanged.connect(lambda: clipboard_changes.append(True))
    messages = []
    monkeypatch.setattr(
        widget,
        "_show_toast",
        lambda message, _duration=0: messages.append(message),
    )

    try:
        display = widget.base_displays["Decimal"]
        display.setText("255")

        display.mouseDoubleClickEvent(None)

        assert clipboard.text() == "255"
        assert clipboard_changes == []
        assert clipboard.signalsBlocked() is False
        assert messages == ["已复制 Decimal"]
    finally:
        clipboard.dataChanged.disconnect()
        widget.close()


def test_unlock_keeps_editor_until_next_source_update(
    monkeypatch,
):
    app = QApplication.instance() or QApplication([])
    widget = CalculatorWidget()
    monkeypatch.setattr(widget, "_show_toast", lambda *_args: None)

    try:
        widget.update_from_clipboard("10", "text")

        assert widget.editor_lock_button.isChecked() is False
        assert widget.editor_lock_button.text() == "Follow"

        cursor = widget.result_display.textCursor()
        cursor.movePosition(QTextCursor.MoveOperation.End)
        widget.result_display.setTextCursor(cursor)
        widget.result_display.insertPlainText("x")

        assert widget.editor_lock_button.isChecked() is True
        assert widget.editor_lock_button.text() == "Locked"

        widget.update_from_clipboard("255", "text")

        assert widget.result_display.toPlainText() == "10x"
        assert widget.base_displays["Decimal"].text() == "255"

        def fail_if_confirmation_is_shown(*_args, **_kwargs):
            raise AssertionError("Unlocking the editor must not show a confirmation")

        monkeypatch.setattr(QMessageBox, "question", fail_if_confirmation_is_shown)
        widget.editor_lock_button.click()

        assert widget.editor_lock_button.isChecked() is False
        assert widget.editor_lock_button.text() == "Follow"
        assert widget.result_display.toPlainText() == "10x"

        widget.update_from_clipboard("512", "text")

        assert widget.editor_lock_button.isChecked() is False
        assert widget.result_display.toPlainText() == "512"
    finally:
        widget.close()


def test_forced_editor_clear_overrides_lock(monkeypatch):
    app = QApplication.instance() or QApplication([])
    widget = CalculatorWidget()
    monkeypatch.setattr(widget, "_show_toast", lambda *_args: None)

    try:
        widget.update_from_clipboard("secret", "text")
        widget.result_display.insertPlainText("-edited")

        assert widget.editor_lock_button.isChecked() is True

        widget.update_from_clipboard("", "text", force_editor=True)

        assert widget.result_display.toPlainText() == ""
        assert widget.editor_lock_button.isChecked() is False
        assert widget.editor_lock_button.text() == "Follow"
    finally:
        widget.close()


def test_external_open_uses_subethaedit_with_json_snapshot(
    tmp_path,
    monkeypatch,
):
    app = QApplication.instance() or QApplication([])
    widget = CalculatorWidget()
    calls = []
    monkeypatch.setattr(widget, "_show_toast", lambda *_args: None)
    monkeypatch.setattr(tempfile, "tempdir", str(tmp_path))
    editor = tmp_path / "SubEthaEdit.app"
    editor.mkdir()
    monkeypatch.setattr("ui.calculator._SUBETHAEDIT_APP_PATH", str(editor))

    def record_run(command, **kwargs):
        calls.append((command, kwargs))

    monkeypatch.setattr(subprocess, "run", record_run)

    try:
        widget.update_from_clipboard('{"name":"DevBox"}', "text")

        widget.editor_lock_button.click()
        assert widget.editor_lock_button.isChecked() is True
        widget.open_in_external_editor()

        assert widget.editor_lock_button.isChecked() is False
        assert len(calls) == 1
        command, kwargs = calls[0]
        snapshot_path = Path(command[-1])
        assert command[:3] == [
            "open",
            "-a",
            str(editor),
        ]
        assert kwargs["check"] is True
        assert snapshot_path.suffix == ".json"
        assert snapshot_path.read_text(encoding="utf-8") == '{"name":"DevBox"}'
    finally:
        widget.close()
