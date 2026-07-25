from PyQt6.QtCore import QEvent, Qt
from PyQt6.QtWidgets import QApplication, QPushButton

from core.database.models import ClipboardItem
from core.database.db import DB
from core.clipboard.manager import ClipboardManager
from core.services.container import build_service_container
from ui.main_window import ClipboardGUI
from ui.main_window_clipboard_actions import MainWindowClipboardActionsMixin
from ui.main_window_keyboard import MainWindowKeyboardMixin
from ui.main_window_settings import _build_sensitive_keywords_editor
from ui.main_window_windowing import MainWindowWindowingMixin


class _DetailCalculator:
    def __init__(self):
        self.updates = []

    def update_from_clipboard(self, content, content_type):
        self.updates.append((content, content_type))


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
        self.current_item = item

    def currentItem(self):
        return self.current_item

    def count(self):
        return 1 if self.current_item is not None else 0

    def item(self, index):
        if index == 0:
            return self.current_item
        return None

    def setCurrentItem(self, item):
        self.current_item = item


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

    def text(self):
        return self.value

    def clear(self):
        self.value = ""
        self.clear_count += 1


class _KeyboardManager:
    paste_on_enter = False
    shift_enter_plain = True


class _KeyboardHarness(MainWindowKeyboardMixin):
    def __init__(self):
        self._minimal_mode = True
        self.search_input = _SearchInput()
        self.minimal_search_input = _SearchInput("query")
        self.list_widget = _ListWidget(_ListItem(7))
        self.favorites_list = None
        self.clipboard_manager = _KeyboardManager()
        self.pasted = []
        self.copied = []
        self.hidden_count = 0

    def paste_from_clipboard_items(self, item):
        self.pasted.append(item.data(Qt.ItemDataRole.UserRole))

    def copy_from_clipboard_items_quick(self, item):
        self.copied.append(item.data(Qt.ItemDataRole.UserRole))

    def hideToBackground(self):
        self.hidden_count += 1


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
    assert harness._detail_item is None


def test_minimal_enter_pastes_even_when_regular_setting_is_copy():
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


def test_main_window_initializes_mfa_as_collapsed(tmp_path, monkeypatch):
    app = QApplication.instance() or QApplication([])
    monkeypatch.setenv("CLIP_PANEL_DB_PATH", str(tmp_path / "window.db"))
    db = DB()
    services = build_service_container(db, max_items=5)
    services.mfa.add_secret(
        "github",
        "JBSWY3DPEHPK3PXP",
        "GitHub",
    )
    manager = ClipboardManager(services=services)
    window = ClipboardGUI(manager, services.mfa)

    try:
        window.update_mfa_codes()

        assert app is not None
        assert window.mfa_expanded is False
        assert window.mfa_scroll_area.isHidden() is True
        assert window.mfa_toggle_button.text().startswith("▶ 2FA 已遮蔽")
    finally:
        manager._clipboard_poll_timer.stop()
        window.sensitive_indicator.close()
        window.close()
        db.close()
