import logging

from PyQt6.QtCore import QEasingCurve, QPoint, QPropertyAnimation, Qt, QTimer
from PyQt6.QtGui import QCursor, QGuiApplication
from PyQt6.QtWidgets import QListWidgetItem, QMainWindow

from .panel_setup_macos import (
    activate_window,
    capture_frontmost_app,
    configure_floating_panel,
    is_supported as panel_supported,
    set_window_level_pinned,
    sync_native_window_frame,
)

logger = logging.getLogger(__name__)


class MainWindowWindowingMixin:
    _DRAWER_ANIMATION_DURATION_MS = 220

    def _set_locked_size(self, width: int, height: int) -> None:
        """Change the app-controlled size while keeping user resizing disabled."""
        self.setMinimumSize(0, 0)
        self.setMaximumSize(16777215, 16777215)
        self.resize(width, height)
        self.setFixedSize(width, height)

    def _drawer_screen_geometry(self):
        screen = QGuiApplication.screenAt(QCursor.pos())
        if screen is None:
            screen = self.screen()
        if screen is None:
            screen = QGuiApplication.primaryScreen()
        if screen is None:
            return None
        return screen.geometry()

    def _drawer_window_height(self) -> int:
        frame_height = self.frameGeometry().height()
        return frame_height or self.height()

    def _drawer_target_position(self) -> QPoint | None:
        screen_geometry = self._drawer_screen_geometry()
        if screen_geometry is None:
            return None
        x = screen_geometry.left() + (screen_geometry.width() - self.width()) // 2
        return QPoint(x, screen_geometry.top())

    def _drawer_hidden_position(self, target: QPoint | None = None) -> QPoint:
        if target is None:
            target = self._drawer_target_position()
        if target is None:
            target = self.pos()
        return QPoint(target.x(), target.y() - self._drawer_window_height())

    def _start_drawer_animation(
        self,
        start: QPoint,
        end: QPoint,
        finished,
    ) -> None:
        animation = QPropertyAnimation(self, b"pos", self)
        animation.setDuration(self._DRAWER_ANIMATION_DURATION_MS)
        animation.setStartValue(start)
        animation.setEndValue(end)
        animation.setEasingCurve(QEasingCurve.Type.OutCubic)
        animation.finished.connect(finished)
        self._drawer_animation = animation
        animation.start()

    def _show_drawer(self) -> bool:
        target = self._drawer_target_position()
        if target is None:
            self.show()
            return False

        animation = getattr(self, "_drawer_animation", None)
        if animation is not None:
            animation.stop()
        self._drawer_animation = None
        self._drawer_hiding = False
        self.move(self._drawer_hidden_position(target))
        sync_native_window_frame(self)
        self.show()
        return True

    def _start_drawer_show_animation(self) -> None:
        """Start after native activation so Cocoa cannot correct the frame mid-flight."""
        if not getattr(self, "_drawer_animating", False) or self._drawer_hiding:
            return
        target = self._drawer_target_position()
        if target is None:
            return
        hidden = self._drawer_hidden_position(target)
        self.move(hidden)
        self._start_drawer_animation(
            hidden,
            target,
            lambda: self._finish_drawer_show(target),
        )

    def _prepare_drawer_show_animation(self) -> None:
        if not getattr(self, "_drawer_animating", False) or self._drawer_hiding:
            return
        # Let pending focus and layout events settle before moving the window.
        QTimer.singleShot(0, self._start_drawer_show_animation)

    def _finish_drawer_show(self, target: QPoint) -> None:
        self.move(target)
        self._drawer_animation = None
        self._drawer_animating = False

    def _finish_drawer_hide(self) -> None:
        self.hide()
        self._drawer_hiding = False
        self._drawer_animating = False
        self._drawer_animation = None

    def _apply_pending_clipboard_refresh(self) -> None:
        if self.isHidden() or not self.isVisible() or self.isMinimized():
            return

        if (
            getattr(self, "_drawer_animating", False)
            or getattr(self, "_drawer_hiding", False)
        ):
            return

        if not self._has_pending_clipboard_refresh:
            return

        self._has_pending_clipboard_refresh = False
        pending_item = self._pending_clipboard_item
        self._pending_clipboard_item = None

        self.refresh_views()
        if self._minimal_mode or pending_item is None:
            return
        try:
            self._show_detail_item(pending_item)
        except Exception:
            logger.exception("Failed to update calculator from pending clipboard item")

    def focus_search(self):
        if self._minimal_mode:
            if self.minimal_search_input is not None:
                self.minimal_search_input.setFocus(
                    Qt.FocusReason.ShortcutFocusReason
                )
                self.minimal_search_input.selectAll()
            return
        self.search_input.setFocus(Qt.FocusReason.ShortcutFocusReason)
        self.search_input.selectAll()

    def _schedule_search_focus(self) -> None:
        QTimer.singleShot(0, self.focus_search)

    def showEvent(self, event):
        QMainWindow.showEvent(self, event)
        self._ensure_floating_panel_configured()
        # configure_floating_panel forces the status level; re-apply the user's
        # pin choice so an unpinned panel doesn't get silently re-pinned.
        self._apply_pin_level()
        self._sync_pin_button()
        self._apply_pending_clipboard_refresh()
        self._schedule_search_focus()

    def _ensure_floating_panel_configured(self) -> None:
        if getattr(self, "_floating_panel_configured", False):
            return
        if not panel_supported():
            self._floating_panel_configured = True
            return
        ok = configure_floating_panel(self)
        if ok:
            self._floating_panel_configured = True
            logger.info("Floating panel (NSPanel) configured")
        else:
            logger.warning("Floating panel configuration failed; will retry next show")

    def focusInEvent(self, event):
        QMainWindow.focusInEvent(self, event)
        self._apply_pending_clipboard_refresh()
        self._schedule_search_focus()

    def hideToBackground(self):
        if not self.isVisible() or getattr(self, "_drawer_hiding", False):
            return

        target = self._drawer_target_position()
        if target is None:
            self.hide()
            return

        animation = getattr(self, "_drawer_animation", None)
        if animation is not None:
            animation.stop()
        self._drawer_hiding = True
        self._start_drawer_animation(
            self.pos(),
            self._drawer_hidden_position(target),
            self._finish_drawer_hide,
        )

    def show_and_activate(self):
        # Capture the user's current app BEFORE we take key focus, so paste can
        # hand focus back to it later (see restore_app_focus in the paste path).
        self._frontmost_app = capture_frontmost_app()
        is_qt_window = isinstance(self, QMainWindow)
        should_animate_drawer = False
        if is_qt_window:
            should_animate_drawer = self._show_drawer()
        else:
            self.show()
        self.setWindowState(
            self.windowState() & ~Qt.WindowState.WindowMinimized
        )
        if not is_qt_window:
            self.raise_()
        # A regular/tool window only receives keyboard events while its
        # application is active. The original app was captured above and is
        # restored by the paste path after this panel hides.
        if not activate_window(self):
            # Non-macOS fallback (or pyobjc failure): use Qt activation.
            self.raise_()
            self.activateWindow()
        self._apply_pending_clipboard_refresh()
        self._schedule_search_focus()
        if should_animate_drawer:
            self._drawer_animating = True
            QTimer.singleShot(0, self._prepare_drawer_show_animation)

    def toggle_visibility(self):
        if self.isVisible():
            self.hideToBackground()
        else:
            self.show_and_activate()

    def unregister_global_hotkey(self) -> None:
        if self.global_hotkey is None:
            return
        self.global_hotkey.unregister()

    def toggle_window_top(self):
        self.is_top = not self.is_top
        self.clipboard_manager.set_window_pinned(self.is_top)
        if panel_supported():
            # In-place NSWindow level change: no native rebuild, no flicker.
            set_window_level_pinned(self, self.is_top)
        else:
            self.setWindowFlag(Qt.WindowType.WindowStaysOnTopHint, self.is_top)
            self.setAttribute(Qt.WidgetAttribute.WA_AlwaysStackOnTop, self.is_top)
            if self.isVisible():
                self.show()
        self._sync_pin_button()

    def _apply_pin_level(self) -> None:
        if panel_supported():
            set_window_level_pinned(self, self.is_top)

    def _sync_pin_button(self) -> None:
        pin_button = getattr(getattr(self, "title_bar", None), "pin_button", None)
        if pin_button is None:
            return
        pin_button.blockSignals(True)
        pin_button.setChecked(self.is_top)
        pin_button.blockSignals(False)

    def mousePressEvent(self, event):
        self.old_pos = None

    def mouseMoveEvent(self, event):
        self.old_pos = None

    def mouseReleaseEvent(self, event):
        self.old_pos = None

    def setOpacity(self, opacity):
        value = opacity / 100.0
        self.setWindowOpacity(value)

    def pin_item(self, item_id):
        self.clipboard_manager.pin_item(item_id)
        self.update_list()

    def closeEvent(self, event):
        QMainWindow.closeEvent(self, event)

    def hideEvent(self, event):
        if getattr(self, "calculator", None) is not None:
            self.calculator.release_editor_lock()
        QMainWindow.hideEvent(self, event)

    def toggle_maximize(self):
        return

    def _on_clipboard_item_changed(self, item):
        self._pending_clipboard_item = item
        self._has_pending_clipboard_refresh = True

        if (
            self.isHidden()
            or not self.isVisible()
            or self.isMinimized()
            or getattr(self, "_drawer_animating", False)
            or getattr(self, "_drawer_hiding", False)
        ):
            return

        self._apply_pending_clipboard_refresh()

    def update_favorites(self, items=None):
        self.favorites_list.clear()
        favorite_items = (
            items if items is not None else self.clipboard_manager.favorite_items
        )
        for item in favorite_items:
            if item.tags:
                favorite_item = QListWidgetItem()
                display_text = f" {' / '.join(item.tags)} "
                favorite_item.setText(display_text)
                favorite_item.setData(Qt.ItemDataRole.UserRole, item.id)
                self.favorites_list.addItem(favorite_item)
