from PyQt6.QtCore import QEvent, Qt
from PyQt6.QtTest import QTest
from PyQt6.QtWidgets import QApplication, QComboBox, QProgressBar, QPushButton

import ui.main_window_windowing as main_window_windowing
from core.database.models import ClipboardItem
from core.database.db import DB
from core.clipboard.manager import ClipboardManager
from core.services.container import build_service_container
from ui.main_window import ClipboardGUI
from ui.main_window_clipboard_actions import MainWindowClipboardActionsMixin
from ui.main_window_keyboard import MainWindowKeyboardMixin
from ui.main_window_settings import _build_sensitive_keywords_editor
from ui.main_window_windowing import MainWindowWindowingMixin
from ui.styles import CODE_DISPLAY


class _DetailCalculator:
    def __init__(self):
        self.updates = []
        self.forced_updates = []

    def update_from_clipboard(
        self,
        content,
        content_type,
        *,
        force_editor=False,
        item_id=None,
        content_hash=None,
    ):
        self.updates.append((content, content_type))
        self.forced_updates.append(force_editor)


class _DetailManager:
    def __init__(self, *, hidden):
        self.hidden = hidden
        self.items = []
        self.favorite_items = []

    def is_panel_hidden(self, _item):
        return self.hidden

    def get_image_payload(self, _item_id):
        return None


class _DetailHarness(
    MainWindowClipboardActionsMixin,
    MainWindowWindowingMixin,
):
    def __init__(self, manager):
        self.clipboard_manager = manager
        self.calculator = _DetailCalculator()
        self._detail_item = None
        self._has_pending_clipboard_refresh = False
        self._pending_clipboard_item = None
        self._minimal_mode = False
        self.refresh_count = 0

    def isHidden(self):
        return False

    def isVisible(self):
        return True

    def isMinimized(self):
        return False

    def refresh_views(self):
        self.refresh_count += 1


class _ListItem:
    def __init__(self, item_id):
        self.item_id = item_id

    def data(self, _role):
        return self.item_id


class _ListWidget:
    def __init__(self, item):
        self.items = item if isinstance(item, list) else [item]
        self.current_item = self.items[0] if self.items else None
        self.focus_count = 0

    def currentItem(self):
        return self.current_item

    def count(self):
        return len(self.items)

    def item(self, index):
        return self.items[index] if 0 <= index < len(self.items) else None

    def setCurrentItem(self, item):
        self.current_item = item

    def setCurrentRow(self, index):
        self.current_item = self.item(index)

    def setFocus(self):
        self.focus_count += 1


class _KeyEvent:
    def __init__(self, key, modifiers=Qt.KeyboardModifier.NoModifier):
        self._key = key
        self._modifiers = modifiers

    def type(self):
        return QEvent.Type.KeyPress

    def key(self):
        return self._key

    def modifiers(self):
        return self._modifiers

    def text(self):
        return ""


class _SearchInput:
    def __init__(self, text=""):
        self.value = text
        self.clear_count = 0
        self.focus_count = 0
        self.select_all_count = 0

    def text(self):
        return self.value

    def clear(self):
        self.value = ""
        self.clear_count += 1

    def setFocus(self, *_args):
        self.focus_count += 1

    def selectAll(self):
        self.select_all_count += 1


class _KeyboardManager:
    shift_enter_plain = True


class _KeyboardHarness(MainWindowKeyboardMixin, MainWindowWindowingMixin):
    _TEXTUAL_TYPES = frozenset({"text", "url"})

    def __init__(self):
        self._minimal_mode = True
        self.search_input = _SearchInput()
        self.minimal_search_input = _SearchInput("query")
        self.list_widget = _ListWidget(_ListItem(7))
        self.favorites_list = None
        self.clipboard_manager = _KeyboardManager()
        self.pasted = []
        self.copied = []
        self.favorite_pasted = []
        self.favorite_copied = []
        self.plain_copied = []
        self.hidden_count = 0

    def paste_from_clipboard_items(self, item):
        self.pasted.append(item.data(Qt.ItemDataRole.UserRole))

    def copy_from_clipboard_items_quick(self, item):
        self.copied.append(item.data(Qt.ItemDataRole.UserRole))

    def paste_from_favorite(self, item):
        self.favorite_pasted.append(item.data(Qt.ItemDataRole.UserRole))

    def copy_from_favorite(self, item):
        self.favorite_copied.append(item.data(Qt.ItemDataRole.UserRole))

    def _find_item_by_id(self, item_id):
        return ClipboardItem(
            id=item_id,
            content="plain text",
            content_type="text",
        )

    def copy_item_as_plain_text(self, item):
        self.plain_copied.append(item.id)

    def hideToBackground(self):
        self.hidden_count += 1


class _ActivationHarness(MainWindowWindowingMixin):
    def __init__(self):
        self.calls = []
        self._frontmost_app = None

    def show(self):
        self.calls.append("show")

    def windowState(self):
        return Qt.WindowState.WindowMinimized

    def setWindowState(self, state):
        self.calls.append(("state", state))

    def raise_(self):
        self.calls.append("raise")

    def activateWindow(self):
        self.calls.append("qt_activate")

    def _apply_pending_clipboard_refresh(self):
        self.calls.append("refresh")

    def _schedule_search_focus(self):
        self.calls.append("focus")


def test_sensitive_keywords_editor_is_collapsed_by_default():
    app = QApplication.instance() or QApplication([])
    header, editor = _build_sensitive_keywords_editor(["token", "password"])
    toggle = header.findChild(QPushButton)

    assert app is not None
    assert editor.isHidden() is True
    assert editor.toPlainText() == "token\npassword"
    assert toggle is not None
    assert toggle.text() == "编辑"

    toggle.setChecked(True)

    assert editor.isHidden() is False
    assert toggle.text() == "收起"


def test_hidden_item_never_updates_detail_panel():
    item = ClipboardItem(id=1, content="secret-value", content_type="text")
    manager = _DetailManager(hidden=True)
    harness = _DetailHarness(manager)

    assert harness._show_detail_item(item) is False
    assert harness.calculator.updates == [("", "text")]
    assert harness._detail_item is None


def test_hidden_favorite_never_updates_detail_panel():
    item = ClipboardItem(id=4, content="favorite-secret", content_type="text")
    manager = _DetailManager(hidden=True)
    manager.favorite_items = [item]
    harness = _DetailHarness(manager)

    harness.show_favorite_content(_ListItem(item.id))

    assert harness.calculator.updates == [("", "text")]
    assert harness._detail_item is None


def test_pending_hidden_item_clears_detail_instead_of_displaying():
    item = ClipboardItem(id=2, content="secret-value", content_type="text")
    manager = _DetailManager(hidden=True)
    harness = _DetailHarness(manager)
    harness._has_pending_clipboard_refresh = True
    harness._pending_clipboard_item = item

    harness._apply_pending_clipboard_refresh()

    assert harness.refresh_count == 1
    assert harness.calculator.updates == [("", "text")]
    assert harness._has_pending_clipboard_refresh is False
    assert harness._pending_clipboard_item is None


def test_new_sensitive_rule_clears_current_detail():
    item = ClipboardItem(id=3, content="new-secret", content_type="text")
    manager = _DetailManager(hidden=False)
    harness = _DetailHarness(manager)

    assert harness._show_detail_item(item) is True
    assert harness.calculator.updates == [("new-secret", "text")]

    manager.hidden = True
    harness._refresh_detail_visibility()

    assert harness.calculator.updates[-1] == ("", "text")
    assert harness.calculator.forced_updates[-1] is True
    assert harness._detail_item is None


def test_minimal_enter_always_pastes():
    harness = _KeyboardHarness()
    event = _KeyEvent(Qt.Key.Key_Return)

    harness._activate_current_clipboard_item(event)

    assert harness.pasted == [7]
    assert harness.copied == []


def test_minimal_shift_enter_only_copies():
    harness = _KeyboardHarness()
    event = _KeyEvent(
        Qt.Key.Key_Return,
        Qt.KeyboardModifier.ShiftModifier,
    )

    harness._activate_current_clipboard_item(event)

    assert harness.pasted == []
    assert harness.copied == [7]
    assert harness.hidden_count == 0


def test_regular_enter_always_pastes():
    harness = _KeyboardHarness()
    harness._minimal_mode = False
    event = _KeyEvent(Qt.Key.Key_Return)

    harness._activate_current_clipboard_item(event)

    assert harness.pasted == [7]
    assert harness.copied == []


def test_regular_shift_enter_always_copies():
    harness = _KeyboardHarness()
    harness._minimal_mode = False
    harness.clipboard_manager.shift_enter_plain = False
    event = _KeyEvent(
        Qt.Key.Key_Return,
        Qt.KeyboardModifier.ShiftModifier,
    )

    harness._activate_current_clipboard_item(event)

    assert harness.pasted == []
    assert harness.copied == [7]


def test_regular_shift_enter_copies_text_as_plain_text_when_enabled():
    harness = _KeyboardHarness()
    harness._minimal_mode = False
    event = _KeyEvent(
        Qt.Key.Key_Return,
        Qt.KeyboardModifier.ShiftModifier,
    )

    harness._activate_current_clipboard_item(event)

    assert harness.pasted == []
    assert harness.copied == []
    assert harness.plain_copied == [7]


def test_favorite_enter_pastes_and_shift_enter_copies():
    harness = _KeyboardHarness()
    harness._minimal_mode = False
    harness.favorites_list = _ListWidget(_ListItem(11))

    harness._activate_current_favorite_item(_KeyEvent(Qt.Key.Key_Return))
    harness._activate_current_favorite_item(
        _KeyEvent(
            Qt.Key.Key_Return,
            Qt.KeyboardModifier.ShiftModifier,
        )
    )

    assert harness.favorite_pasted == [11]
    assert harness.favorite_copied == [11]


def test_search_down_focuses_first_selectable_candidate():
    harness = _KeyboardHarness()
    placeholder = _ListItem(None)
    candidate = _ListItem(9)
    harness.list_widget = _ListWidget([placeholder, candidate])
    event = _KeyEvent(Qt.Key.Key_Down)

    consumed = harness.eventFilter(harness.minimal_search_input, event)

    assert consumed is True
    assert harness.list_widget.focus_count == 1
    assert harness.list_widget.currentItem() is candidate


def test_minimal_search_enter_activates_first_candidate():
    harness = _KeyboardHarness()
    event = _KeyEvent(Qt.Key.Key_Return)

    consumed = harness.eventFilter(harness.minimal_search_input, event)

    assert consumed is True
    assert harness.pasted == [7]


def test_minimal_escape_hides_without_clearing_search():
    harness = _KeyboardHarness()
    event = _KeyEvent(Qt.Key.Key_Escape)

    consumed = harness.eventFilter(harness.minimal_search_input, event)

    assert consumed is True
    assert harness.hidden_count == 1
    assert harness.minimal_search_input.text() == "query"
    assert harness.minimal_search_input.clear_count == 0


def test_search_focus_is_deferred_until_window_activation_finishes(monkeypatch):
    harness = _KeyboardHarness()
    callbacks = []
    monkeypatch.setattr(
        main_window_windowing.QTimer,
        "singleShot",
        lambda delay, callback: callbacks.append((delay, callback)),
    )

    MainWindowWindowingMixin._schedule_search_focus(harness)

    assert harness.minimal_search_input.focus_count == 0
    assert len(callbacks) == 1
    assert callbacks[0][0] == 0

    callbacks[0][1]()

    assert harness.minimal_search_input.focus_count == 1
    assert harness.minimal_search_input.select_all_count == 1


def test_show_and_activate_captures_previous_app_before_native_activation(
    monkeypatch,
):
    harness = _ActivationHarness()
    previous_app = object()
    monkeypatch.setattr(
        main_window_windowing,
        "capture_frontmost_app",
        lambda: harness.calls.append("capture") or previous_app,
    )
    monkeypatch.setattr(
        main_window_windowing,
        "activate_window",
        lambda widget: harness.calls.append(("native_activate", widget)) or True,
    )

    harness.show_and_activate()

    assert harness._frontmost_app is previous_app
    assert harness.calls == [
        "capture",
        "show",
        ("state", Qt.WindowState.WindowNoState),
        "raise",
        ("native_activate", harness),
        "refresh",
        "focus",
    ]


def test_shown_window_focuses_search_and_down_enters_candidates(
    tmp_path,
    monkeypatch,
):
    app = QApplication.instance() or QApplication([])
    monkeypatch.setenv("CLIP_PANEL_DB_PATH", str(tmp_path / "focus.db"))
    db = DB()
    services = build_service_container(db, max_items=5)
    services.history.record(
        ClipboardItem(content="candidate", content_type="text")
    )
    manager = ClipboardManager(services=services)
    window = ClipboardGUI(manager, services.mfa)

    try:
        window.show_and_activate()
        app.processEvents()

        assert app.focusWidget() is window.search_input

        QTest.keyClick(window.search_input, Qt.Key.Key_Down)

        assert app.focusWidget() is window.list_widget
        assert window.list_widget.currentItem() is not None
        assert window.list_widget.currentItem().data(
            Qt.ItemDataRole.UserRole
        ) is not None
    finally:
        manager._clipboard_poll_timer.stop()
        window.sensitive_indicator.close()
        window.close()
        db.close()


def test_main_window_shows_mfa_dropdown_with_one_shared_progress_bar(
    tmp_path,
    monkeypatch,
):
    app = QApplication.instance() or QApplication([])
    monkeypatch.setenv("CLIP_PANEL_DB_PATH", str(tmp_path / "window.db"))
    db = DB()
    services = build_service_container(db, max_items=5)
    services.mfa.add_secret(
        "github",
        "JBSWY3DPEHPK3PXP",
        "GitHub",
    )
    services.mfa.add_secret(
        "gitlab",
        "JBSWY3DPEHPK3PXP",
        "GitLab",
    )
    manager = ClipboardManager(services=services)
    window = ClipboardGUI(manager, services.mfa)

    try:
        window.update_mfa_codes()

        assert app is not None
        assert window.testAttribute(
            Qt.WidgetAttribute.WA_ShowWithoutActivating
        ) is False
        assert isinstance(window.mfa_selector, QComboBox)
        assert window.mfa_selector.isHidden() is False
        assert window.mfa_selector.isEnabled() is True
        assert window.mfa_selector.count() == 2
        assert window.mfa_selector.itemText(0) == "github"
        assert window.mfa_title_label.text() == "2FA（2）"
        assert window.mfa_section.findChildren(QProgressBar) == [
            window.mfa_progress
        ]
        content_layout = window.mfa_content_container.layout()
        assert content_layout.count() == 2
        assert content_layout.itemAt(0).widget() is window.mfa_list
        assert content_layout.itemAt(content_layout.count() - 1).widget() is (
            window.mfa_progress
        )
        assert window.mfa_progress.parent() is window.mfa_content_container
        assert list(window.mfa_displays) == [1]
        assert window.mfa_selector.parent() is window.mfa_displays[1]["row"]

        window.mfa_selector.setCurrentIndex(1)

        assert list(window.mfa_displays) == [2]
        assert window.mfa_selector.parent() is window.mfa_displays[2]["row"]
        assert all(
            "progress" not in display
            for display in window.mfa_displays.values()
        )

        code_display = window.mfa_displays[2]["code_display"]
        QTest.mouseClick(code_display, Qt.MouseButton.LeftButton)
        assert QApplication.clipboard().text() == code_display.text()
        assert "rgba(10, 132, 255, 0.58)" in code_display.styleSheet()

        QTest.qWait(450)
        assert code_display.styleSheet() == CODE_DISPLAY
    finally:
        manager._clipboard_poll_timer.stop()
        window.sensitive_indicator.close()
        window.close()
        db.close()
