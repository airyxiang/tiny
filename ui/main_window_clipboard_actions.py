import logging
import sys

from PyQt6.QtCore import Qt, QMimeData, QTimer, QUrl
from PyQt6.QtWidgets import QApplication, QListWidgetItem, QMessageBox
from core.clipboard.image_payload import decode_image_payload_to_pixmap
from pynput.keyboard import Controller, Key

from .main_window_views import _extract_local_paths

logger = logging.getLogger(__name__)


class MainWindowClipboardActionsMixin:
    def copy_item_to_clipboard(self, item, clipboard_items):
        item_id = item.data(Qt.ItemDataRole.UserRole)
        clipboard = QApplication.clipboard()

        for clipboard_item in clipboard_items:
            if clipboard_item.id != item_id:
                continue

            previously_blocked = clipboard.signalsBlocked()
            clipboard.blockSignals(True)
            try:
                if clipboard_item.content_type == "text":
                    clipboard.setText(clipboard_item.content)
                elif clipboard_item.content_type == "image":
                    try:
                        payload = clipboard_item.content or ""
                        if not payload:
                            payload = (
                                self.clipboard_manager.get_image_payload(
                                    clipboard_item.id
                                )
                                or ""
                            )
                        pixmap = decode_image_payload_to_pixmap(payload)
                        if pixmap is None or pixmap.isNull():
                            logger.warning(
                                "Clipboard image payload could not be decoded."
                            )
                        else:
                            clipboard.setPixmap(pixmap)
                    except Exception:
                        logger.exception("Failed to copy image to clipboard")
                elif clipboard_item.content_type in {"url", "file-promise"}:
                    paths = _extract_local_paths(clipboard_item.content)
                    if paths:
                        mime_data = QMimeData()
                        mime_data.setUrls([QUrl.fromLocalFile(path) for path in paths])
                        clipboard.setMimeData(mime_data)
                    else:
                        clipboard.setText(clipboard_item.content)
                elif clipboard_item.content_type == "binary":
                    QMessageBox.warning(self, "错误", "无法复制二进制数据")
            finally:
                clipboard.blockSignals(previously_blocked)
            return clipboard_item
        return None

    def _on_clipboard_current_item_changed(self, current, _previous):
        if current is None:
            return
        if self._minimal_mode:
            return
        self.show_item_content(current)

    def _on_clipboard_item_clicked(self, item):
        if not self._minimal_mode:
            return
        self.copy_from_clipboard_items_quick(item)

    def show_item_content(self, item):
        """显示选中项的内容"""
        item_id = item.data(Qt.ItemDataRole.UserRole)
        for clipboard_item in self.clipboard_manager.items:
            if clipboard_item.id == item_id:
                content = clipboard_item.content
                if clipboard_item.content_type == "image" and not content:
                    content = self.clipboard_manager.get_image_payload(item_id) or ""
                self.calculator.update_from_clipboard(
                    content,
                    clipboard_item.content_type,
                )
                break

    def show_favorite_content(self, item: QListWidgetItem):
        """显示收藏项的内容"""
        item_id = item.data(Qt.ItemDataRole.UserRole)
        for favorite_item in self.clipboard_manager.favorite_items:
            if favorite_item.id == item_id:
                self.calculator.update_from_clipboard(
                    favorite_item.content,
                    favorite_item.content_type,
                )
                break

    def show_copy_success_toast(self):
        """异步显示复制成功的提示"""
        from ui.toast import ToastNotification

        toast = ToastNotification("复制成功", self, 3000)
        toast.show_toast()

    def copy_from_clipboard_items(self, item):
        clipboard_item = self.copy_item_to_clipboard(
            item,
            self.clipboard_manager.items,
        )
        if clipboard_item is None:
            return

        self.clipboard_manager.touch_item(clipboard_item.id)
        self.refresh_views()
        QTimer.singleShot(0, self.show_copy_success_toast)

    def copy_from_clipboard_items_quick(self, item):
        clipboard_item = self.copy_item_to_clipboard(
            item,
            self.clipboard_manager.items,
        )
        if clipboard_item is None:
            return

    def paste_from_clipboard_items(self, item):
        clipboard_item = self.copy_item_to_clipboard(
            item,
            self.clipboard_manager.items,
        )
        if clipboard_item is None:
            return

        self.hideToBackground()
        QTimer.singleShot(80, self._send_paste_keystroke)

    def copy_from_favorite(self, item):
        """处理收藏区域双击事件"""
        clipboard_item = self.copy_item_to_clipboard(
            item,
            self.clipboard_manager.favorite_items,
        )
        if clipboard_item is None:
            return
        QTimer.singleShot(0, self.show_copy_success_toast)

    def _send_paste_keystroke(self):
        try:
            controller = Controller()
            modifier = Key.cmd if sys.platform == "darwin" else Key.ctrl
            with controller.pressed(modifier):
                controller.press("v")
                controller.release("v")
        except Exception:
            logger.exception("Failed to send paste keystroke")
