import logging
import sys

from PyQt6.QtCore import QEvent, QTimer, Qt
from PyQt6.QtGui import QKeySequence, QShortcut
from PyQt6.QtWidgets import QApplication, QMainWindow

logger = logging.getLogger(__name__)

from .main_window_clipboard_actions import MainWindowClipboardActionsMixin
from .main_window_keyboard import MainWindowKeyboardMixin
from .main_window_layout import MainWindowLayoutMixin
from .main_window_mfa import MainWindowMFAMixin
from .main_window_settings import MainWindowSettingsMixin
from .main_window_views import MainWindowViewsMixin
from .main_window_windowing import MainWindowWindowingMixin
from .panel_setup_macos import install_command_q_hold_filter


# Feature behaviour is split across the mixins above. We deliberately do NOT
# multiple-inherit them together with QMainWindow: PyQt6 crashes while building
# the dynamic QMetaObject for such a mixin+QObject hierarchy. Instead we copy the
# mixin methods onto ClipboardGUI after the class is defined (see the binding loop
# at the bottom of this module). This keeps single inheritance from QMainWindow
# while still meaning a new method added to any mixin is available automatically,
# with no per-method wiring here.
_FEATURE_MIXINS = (
    MainWindowLayoutMixin,
    MainWindowViewsMixin,
    MainWindowClipboardActionsMixin,
    MainWindowMFAMixin,
    MainWindowSettingsMixin,
    MainWindowKeyboardMixin,
    MainWindowWindowingMixin,
)


class ClipboardGUI(QMainWindow):
    def __init__(self, clipboard_manager, mfa_service):
        super().__init__()
        self.clipboard_manager = clipboard_manager
        self.mfa_service = mfa_service
        self.clipboard_manager.content_changed.connect(self._on_clipboard_item_changed)
        self.clipboard_manager.sensitive_state_changed.connect(
            self._on_sensitive_state_changed
        )
        from .sensitive_indicator import SensitiveIndicator
        self.sensitive_indicator = SensitiveIndicator()
        self._has_pending_clipboard_refresh = False
        self._pending_clipboard_item = None
        self._detail_item = None
        self._clipboard_view_mode = "cards"
        self._saved_clipboard_view_mode = "cards"
        self._minimal_mode = False
        self._loading_more = False
        self._mfa_last_slot: int | None = None
        self.list_widget = None
        self.minimal_search_input = None
        self._normal_size_before_minimal: tuple[int, int] | None = None
        self.init_ui()
        self.old_pos = None
        self.is_top = clipboard_manager.window_pinned
        self._frontmost_app = None
        self.global_hotkey = None

        self.setWindowFlags(
            Qt.WindowType.FramelessWindowHint
            | Qt.WindowType.WindowMaximizeButtonHint
            | Qt.WindowType.WindowMinimizeButtonHint
        )

        self.setAttribute(Qt.WidgetAttribute.WA_QuitOnClose, False)
        self.setAttribute(Qt.WidgetAttribute.WA_MacAlwaysShowToolWindow, True)

        self.refresh_views()

        self.setWindowFlags(
            Qt.WindowType.FramelessWindowHint
            | Qt.WindowType.WindowMaximizeButtonHint
        )
        if sys.platform == "darwin":
            self.setWindowFlag(Qt.WindowType.Tool, True)

        self._floating_panel_configured = False
        self._drawer_animation = None
        self._drawer_hiding = False
        self._drawer_animating = False
        self._quit_hold_active = False
        self._quit_hold_timer = QTimer(self)
        self._quit_hold_timer.setSingleShot(True)
        self._quit_hold_timer.setInterval(1000)
        self._quit_hold_timer.timeout.connect(self._quit_after_hold)
        app = QApplication.instance()
        if app is not None:
            app.installEventFilter(self)
            install_command_q_hold_filter(
                app,
                self._begin_quit_hold,
                self._cancel_quit_hold,
            )

        self.shortcut_search = QShortcut(QKeySequence("Ctrl+F"), self)
        self.shortcut_search.activated.connect(self.focus_search)

        self.shortcut_close = QShortcut(QKeySequence.StandardKey.Close, self)
        self.shortcut_close.activated.connect(self.hideToBackground)

    def _begin_quit_hold(self) -> None:
        if self._quit_hold_active:
            return
        self._quit_hold_active = True
        self._quit_hold_timer.start()
        from ui.toast import ToastNotification

        ToastNotification(
            "按住 Command+Q",
            self,
            1200,
        ).show_toast()

    def _cancel_quit_hold(self) -> None:
        if not self._quit_hold_active:
            return
        self._quit_hold_active = False
        self._quit_hold_timer.stop()

    def _quit_after_hold(self) -> None:
        if not self._quit_hold_active:
            return
        self._quit_hold_active = False
        QApplication.exit(0)

    def _handle_quit_hold_event(self, event) -> bool:
        event_type = event.type()
        if event_type == QEvent.Type.ApplicationDeactivate:
            self._cancel_quit_hold()
            return False

        if event_type == QEvent.Type.KeyPress:
            if (
                event.key() == Qt.Key.Key_Q
                and event.modifiers() & Qt.KeyboardModifier.MetaModifier
                and not event.isAutoRepeat()
            ):
                self._begin_quit_hold()
                return True
            return False

        if event_type == QEvent.Type.KeyRelease and self._quit_hold_active:
            if event.key() in (Qt.Key.Key_Q, Qt.Key.Key_Meta):
                self._cancel_quit_hold()
                return True
        return False

    def _on_sensitive_state_changed(self, active: bool, _snapshot: str) -> None:
        if active and self.clipboard_manager.sensitive_indicator_enabled:
            self.sensitive_indicator.show_at_corner(
                self.clipboard_manager.sensitive_indicator_corner
            )
        else:
            self.sensitive_indicator.hide()
        self.refresh_views()
        self._refresh_detail_visibility()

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


def _bind_mixin_methods(target, mixins):
    """Copy each mixin's members (methods and class-level constants) onto target.

    Members defined directly on ``target`` (e.g. __init__, _on_compare_requested)
    take precedence and are never overwritten. Qt event-handler overrides such as
    showEvent/eventFilter are plain methods on the mixins and become overrides on
    ``target`` exactly as if they had been written in its class body. Non-callable
    class attributes (e.g. _TEXTUAL_TYPES) are copied too, so a mixin method can
    reference ``self.<constant>``.
    """
    own = set(vars(target))
    for mixin in mixins:
        for name, attr in vars(mixin).items():
            if name.startswith("__") or name in own:
                continue
            setattr(target, name, attr)


_bind_mixin_methods(ClipboardGUI, _FEATURE_MIXINS)
