import logging

from PyQt6.QtCore import Qt, QTimer
from PyQt6.QtWidgets import QListWidgetItem, QMainWindow

from .panel_setup_macos import (
    activate_window,
    capture_frontmost_app,
    configure_floating_panel,
    is_supported as panel_supported,
    set_window_level_pinned,
)

logger = logging.getLogger(__name__)


class MainWindowWindowingMixin:
    def _apply_pending_clipboard_refresh(self) -> None:
        if self.isHidden() or not self.isVisible() or self.isMinimized():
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
        self.hide()

    def show_and_activate(self):
        # Capture the user's current app BEFORE we take key focus, so paste can
        # hand focus back to it later (see restore_app_focus in the paste path).
        self._frontmost_app = capture_frontmost_app()
        self.show()
        self.setWindowState(
            self.windowState() & ~Qt.WindowState.WindowMinimized
        )
        self.raise_()
        # A regular/tool window only receives keyboard events while its
        # application is active. The original app was captured above and is
        # restored by the paste path after this panel hides.
        if not activate_window(self):
            # Non-macOS fallback (or pyobjc failure): use Qt activation.
            self.activateWindow()
        self._apply_pending_clipboard_refresh()
        self._schedule_search_focus()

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
        if event.button() == Qt.MouseButton.LeftButton:
            self.old_pos = event.globalPosition().toPoint()

    def mouseMoveEvent(self, event):
        if self.old_pos:
            delta = event.globalPosition().toPoint() - self.old_pos
            self.move(self.pos() + delta)
            self.old_pos = event.globalPosition().toPoint()

    def mouseReleaseEvent(self, event):
        self.old_pos = None

    def setOpacity(self, opacity):
        value = opacity / 100.0
        self.setWindowOpacity(value)

    def pin_item(self, item_id):
        self.clipboard_manager.pin_item(item_id)
        self.update_list()

    def closeEvent(self, event):
        event.ignore()
        self.hide()

    def hideEvent(self, event):
        if getattr(self, "calculator", None) is not None:
            self.calculator.release_editor_lock()
        QMainWindow.hideEvent(self, event)

    def toggle_maximize(self):
        if self.isMaximized():
            self.showNormal()
            self.title_bar.max_button.setText("+")
        else:
            self.showMaximized()

    def resizeEvent(self, event):
        QMainWindow.resizeEvent(self, event)
        self.background.setGeometry(0, 0, self.width(), self.height())

    def _on_clipboard_item_changed(self, item):
        self._pending_clipboard_item = item
        self._has_pending_clipboard_refresh = True

        if self.isHidden() or not self.isVisible() or self.isMinimized():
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
