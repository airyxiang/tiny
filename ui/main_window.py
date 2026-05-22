import logging
import sys

from PyQt6.QtCore import Qt
from PyQt6.QtGui import QKeySequence, QShortcut
from PyQt6.QtWidgets import QMainWindow

logger = logging.getLogger(__name__)

from .main_window_clipboard_actions import MainWindowClipboardActionsMixin
from .main_window_keyboard import MainWindowKeyboardMixin
from .main_window_layout import MainWindowLayoutMixin
from .main_window_mfa import MainWindowMFAMixin
from .main_window_settings import MainWindowSettingsMixin
from .main_window_views import MainWindowViewsMixin
from .main_window_windowing import MainWindowWindowingMixin


class ClipboardGUI(
    QMainWindow,
):
    open_settings = MainWindowSettingsMixin.open_settings
    _apply_global_hotkey = MainWindowSettingsMixin._apply_global_hotkey

    update_mfa_codes = MainWindowMFAMixin.update_mfa_codes
    update_mfa_codes_if_needed = MainWindowMFAMixin.update_mfa_codes_if_needed
    add_mfa_code = MainWindowMFAMixin.add_mfa_code

    init_ui = MainWindowLayoutMixin.init_ui
    _build_search_input = MainWindowLayoutMixin._build_search_input
    _build_clipboard_panel = MainWindowLayoutMixin._build_clipboard_panel
    _build_right_panel = MainWindowLayoutMixin._build_right_panel
    _apply_initial_window_geometry = MainWindowLayoutMixin._apply_initial_window_geometry
    toggle_minimal_mode = MainWindowLayoutMixin.toggle_minimal_mode
    _apply_minimal_mode = MainWindowLayoutMixin._apply_minimal_mode

    _on_view_toggle = MainWindowViewsMixin._on_view_toggle
    _apply_clipboard_view_mode = MainWindowViewsMixin._apply_clipboard_view_mode
    _get_item_base_color = MainWindowViewsMixin._get_item_base_color
    _blend_colors = MainWindowViewsMixin._blend_colors
    _get_item_background_brush = MainWindowViewsMixin._get_item_background_brush
    _on_filter_all_toggled = MainWindowViewsMixin._on_filter_all_toggled
    _on_filter_specific_toggled = MainWindowViewsMixin._on_filter_specific_toggled
    _filter_clipboard_items_by_type = MainWindowViewsMixin._filter_clipboard_items_by_type
    update_list = MainWindowViewsMixin.update_list
    search_items = MainWindowViewsMixin.search_items
    refresh_views = MainWindowViewsMixin.refresh_views
    _match_item_query = MainWindowViewsMixin._match_item_query
    _match_favorite_query = MainWindowViewsMixin._match_favorite_query

    copy_item_to_clipboard = MainWindowClipboardActionsMixin.copy_item_to_clipboard
    _on_clipboard_current_item_changed = (
        MainWindowClipboardActionsMixin._on_clipboard_current_item_changed
    )
    show_item_content = MainWindowClipboardActionsMixin.show_item_content
    show_favorite_content = MainWindowClipboardActionsMixin.show_favorite_content
    show_copy_success_toast = MainWindowClipboardActionsMixin.show_copy_success_toast
    copy_from_clipboard_items = MainWindowClipboardActionsMixin.copy_from_clipboard_items
    copy_from_clipboard_items_quick = (
        MainWindowClipboardActionsMixin.copy_from_clipboard_items_quick
    )
    paste_from_clipboard_items = MainWindowClipboardActionsMixin.paste_from_clipboard_items
    copy_from_favorite = MainWindowClipboardActionsMixin.copy_from_favorite
    _send_paste_keystroke = MainWindowClipboardActionsMixin._send_paste_keystroke
    _on_clipboard_item_clicked = MainWindowClipboardActionsMixin._on_clipboard_item_clicked

    eventFilter = MainWindowKeyboardMixin.eventFilter

    focus_search = MainWindowWindowingMixin.focus_search
    _apply_pending_clipboard_refresh = (
        MainWindowWindowingMixin._apply_pending_clipboard_refresh
    )
    _ensure_floating_panel_configured = (
        MainWindowWindowingMixin._ensure_floating_panel_configured
    )
    showEvent = MainWindowWindowingMixin.showEvent
    focusInEvent = MainWindowWindowingMixin.focusInEvent
    hideToBackground = MainWindowWindowingMixin.hideToBackground
    show_and_activate = MainWindowWindowingMixin.show_and_activate
    toggle_visibility = MainWindowWindowingMixin.toggle_visibility
    unregister_global_hotkey = MainWindowWindowingMixin.unregister_global_hotkey
    toggle_window_top = MainWindowWindowingMixin.toggle_window_top
    mousePressEvent = MainWindowWindowingMixin.mousePressEvent
    mouseMoveEvent = MainWindowWindowingMixin.mouseMoveEvent
    mouseReleaseEvent = MainWindowWindowingMixin.mouseReleaseEvent
    setOpacity = MainWindowWindowingMixin.setOpacity
    pin_item = MainWindowWindowingMixin.pin_item
    closeEvent = MainWindowWindowingMixin.closeEvent
    hideEvent = MainWindowWindowingMixin.hideEvent
    toggle_maximize = MainWindowWindowingMixin.toggle_maximize
    resizeEvent = MainWindowWindowingMixin.resizeEvent
    _on_clipboard_item_changed = MainWindowWindowingMixin._on_clipboard_item_changed
    update_favorites = MainWindowWindowingMixin.update_favorites

    def __init__(self, clipboard_manager):
        super().__init__()
        self.clipboard_manager = clipboard_manager
        self.clipboard_manager.content_changed.connect(self._on_clipboard_item_changed)
        self.clipboard_manager.sensitive_state_changed.connect(
            self._on_sensitive_state_changed
        )
        from .sensitive_indicator import SensitiveIndicator
        self.sensitive_indicator = SensitiveIndicator()
        self._has_pending_clipboard_refresh = False
        self._pending_clipboard_item = None
        self._clipboard_view_mode = "cards"
        self._saved_clipboard_view_mode = "cards"
        self._minimal_mode = False
        self._mfa_last_slot: int | None = None
        self.list_widget = None
        self.minimal_search_input = None
        self._normal_size_before_minimal: tuple[int, int] | None = None
        self.init_ui()
        self.old_pos = None
        self.is_top = False
        self.global_hotkey = None

        self.setWindowFlags(
            Qt.WindowType.FramelessWindowHint
            | Qt.WindowType.WindowMaximizeButtonHint
            | Qt.WindowType.WindowMinimizeButtonHint
        )

        self.setAttribute(Qt.WidgetAttribute.WA_QuitOnClose, False)
        self.setAttribute(Qt.WidgetAttribute.WA_MacAlwaysShowToolWindow, True)
        self.setAttribute(Qt.WidgetAttribute.WA_ShowWithoutActivating, True)

        self.refresh_views()

        self.setWindowFlags(
            Qt.WindowType.FramelessWindowHint
            | Qt.WindowType.WindowMaximizeButtonHint
        )
        if sys.platform == "darwin":
            self.setWindowFlag(Qt.WindowType.Tool, True)

        self._floating_panel_configured = False

        self.shortcut_search = QShortcut(QKeySequence("Ctrl+F"), self)
        self.shortcut_search.activated.connect(self.focus_search)

        self.shortcut_close = QShortcut(QKeySequence.StandardKey.Close, self)
        self.shortcut_close.activated.connect(self.close)

    def _on_sensitive_state_changed(self, active: bool, _snapshot: str) -> None:
        if active and self.clipboard_manager.sensitive_indicator_enabled:
            self.sensitive_indicator.show_at_corner(
                self.clipboard_manager.sensitive_indicator_corner
            )
        else:
            self.sensitive_indicator.hide()
        self.refresh_views()

    def _on_compare_requested(self, left_id: int, right_id: int) -> None:
        from .diff_dialog import DiffDialog
        from ui.toast import ToastNotification

        left = self._find_item_by_id(left_id)
        right = self._find_item_by_id(right_id)
        if left is None or right is None:
            logger.warning(
                "compareRequested: item not found left=%s(found=%s) right=%s(found=%s)",
                left_id,
                left is not None,
                right_id,
                right is not None,
            )
            ToastNotification("找不到对应剪贴板条目", self, 1800).show_toast()
            return
        comparable = {"text", "url", "file-promise"}
        if left.content_type not in comparable or right.content_type not in comparable:
            ToastNotification(
                f"仅支持文本类条目对比（{left.content_type} vs {right.content_type}）",
                self,
                2000,
            ).show_toast()
            return
        dialog = DiffDialog(
            left_text=left.content or "",
            right_text=right.content or "",
            parent=self,
        )
        dialog.exec()

    def _find_item_by_id(self, item_id: int):
        for item in self.clipboard_manager.items:
            if item.id == item_id:
                return item
        return None
