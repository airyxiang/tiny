import logging
import sys

from PyQt6.QtCore import Qt, QMimeData, QTimer, QUrl
from PyQt6.QtWidgets import QApplication, QListWidgetItem, QMenu, QMessageBox
from core.clipboard.image_payload import decode_image_payload_to_pixmap
from pynput.keyboard import Controller, Key

from .main_window_views import _extract_local_paths
from .panel_setup_macos import restore_app_focus
from .styles import CONTEXT_MENU_STYLE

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
                self._show_detail_item(clipboard_item)
                break

    def show_favorite_content(self, item: QListWidgetItem):
        """显示收藏项的内容"""
        item_id = item.data(Qt.ItemDataRole.UserRole)
        for favorite_item in self.clipboard_manager.favorite_items:
            if favorite_item.id == item_id:
                self._show_detail_item(favorite_item)
                break

    def _show_detail_item(self, detail_item) -> bool:
        """Show an item in the detail panel unless display protection hides it."""
        if self.clipboard_manager.is_panel_hidden(detail_item):
            self._clear_detail_preview()
            return False

        content = detail_item.content
        if detail_item.content_type == "image" and not content:
            content = (
                self.clipboard_manager.get_image_payload(detail_item.id)
                or ""
            )
        self.calculator.update_from_clipboard(
            content,
            detail_item.content_type,
            item_id=detail_item.id,
            content_hash=detail_item.content_hash,
        )
        self._detail_item = detail_item
        return True

    def _clear_detail_preview(self) -> None:
        """Clear every detail/conversion field without exposing hidden content."""
        self._detail_item = None
        self.calculator.update_from_clipboard(
            "",
            "text",
            force_editor=True,
            item_id=None,
            content_hash=None,
        )

    def _refresh_detail_visibility(self) -> None:
        """Clear the current detail if updated rules now hide its item."""
        detail_item = self._detail_item
        if (
            detail_item is not None
            and self.clipboard_manager.is_panel_hidden(detail_item)
        ):
            self._clear_detail_preview()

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

        self._dispatch_paste()

    def paste_from_favorite(self, item):
        clipboard_item = self.copy_item_to_clipboard(
            item,
            self.clipboard_manager.favorite_items,
        )
        if clipboard_item is None:
            return

        self._dispatch_paste()

    def _dispatch_paste(self) -> None:
        """Hide the panel, hand focus back to the user's app, then paste.

        Restoring the previously-frontmost application (captured in
        show_and_activate) ensures the synthetic Cmd+V lands in that app rather
        than nowhere. The short delay lets the activation settle first.
        """
        self.hideToBackground()
        restore_app_focus(getattr(self, "_frontmost_app", None))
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

    _TEXTUAL_TYPES = frozenset({"text", "url", "file-promise"})

    def _show_clipboard_context_menu(self, pos) -> None:
        list_item = self.list_widget.itemAt(pos)
        if list_item is None:
            return
        clip_item = self._find_item_by_id(
            list_item.data(Qt.ItemDataRole.UserRole)
        )
        if clip_item is None:
            return

        is_textual = clip_item.content_type in self._TEXTUAL_TYPES
        menu = QMenu(self.list_widget)
        menu.setStyleSheet(CONTEXT_MENU_STYLE)
        act_copy_plain = menu.addAction("以纯文本复制")
        act_paste_plain = menu.addAction("以纯文本粘贴")
        act_copy_plain.setEnabled(is_textual)
        act_paste_plain.setEnabled(is_textual)

        act_json_pretty = act_json_min = act_trim = None
        if is_textual:
            menu.addSeparator()
            act_json_pretty = menu.addAction("JSON 美化")
            act_json_min = menu.addAction("JSON 压缩")
            act_trim = menu.addAction("去除多余空白")

        chosen = menu.exec(self.list_widget.mapToGlobal(pos))
        if chosen is None:
            return
        if chosen is act_copy_plain:
            self.copy_item_as_plain_text(clip_item)
        elif chosen is act_paste_plain:
            self.paste_item_as_plain_text(clip_item)
        elif chosen is act_json_pretty:
            self._apply_text_clean(clip_item, "json_pretty")
        elif chosen is act_json_min:
            self._apply_text_clean(clip_item, "json_minify")
        elif chosen is act_trim:
            self._apply_text_clean(clip_item, "trim")

    def copy_item_as_plain_text(self, clip_item) -> None:
        self._set_clipboard_text(clip_item.content or "", capture=False)
        QTimer.singleShot(0, self.show_copy_success_toast)

    def paste_item_as_plain_text(self, clip_item) -> None:
        self._set_clipboard_text(clip_item.content or "", capture=False)
        self._dispatch_paste()

    def _set_clipboard_text(self, text: str, *, capture: bool) -> None:
        """Put plain text on the clipboard.

        When ``capture`` is False the clipboard change signal is suppressed so
        the manager does not re-record the same item. When True (used for
        transformed text) the manager records the result as a new history entry.
        """
        clipboard = QApplication.clipboard()
        if capture:
            clipboard.setText(text)
            return
        previously_blocked = clipboard.signalsBlocked()
        clipboard.blockSignals(True)
        try:
            clipboard.setText(text)
        finally:
            clipboard.blockSignals(previously_blocked)

    def _apply_text_clean(self, clip_item, kind: str) -> None:
        from ui.toast import ToastNotification

        source = clip_item.content or ""
        if not source.strip():
            return

        if kind == "trim":
            cleaned = self._normalize_whitespace(source)
            if cleaned == source:
                ToastNotification("没有多余空白可清理", self, 1500).show_toast()
                return
            self._set_clipboard_text(cleaned, capture=True)
            ToastNotification("已复制清洗结果", self, 1600).show_toast()
            return

        from core.json_pretty import minify_json_tolerant, pretty_json_tolerant

        transform = pretty_json_tolerant if kind == "json_pretty" else minify_json_tolerant
        result = transform(source)
        if result.parsed_segments == 0:
            ToastNotification("未找到可解析的 JSON 片段", self, 1800).show_toast()
            return

        self._set_clipboard_text(result.text, capture=True)
        label = "美化" if kind == "json_pretty" else "压缩"
        if result.fully_parsed:
            ToastNotification(f"已复制 JSON {label}结果", self, 1600).show_toast()
        else:
            ToastNotification(
                f"已处理 {result.parsed_segments} 段，"
                f"{result.failed_segments} 段保留原样",
                self,
                2200,
            ).show_toast()

    @staticmethod
    def _normalize_whitespace(text: str) -> str:
        from core.text_clean import normalize_whitespace

        return normalize_whitespace(text)

    def _send_paste_keystroke(self):
        try:
            controller = Controller()
            modifier = Key.cmd if sys.platform == "darwin" else Key.ctrl
            with controller.pressed(modifier):
                controller.press("v")
                controller.release("v")
        except Exception:
            logger.exception("Failed to send paste keystroke")
