import logging
import platform
import time
from datetime import datetime
from typing import Optional

from PyQt6.QtCore import QBuffer, QObject, pyqtSignal
from PyQt6.QtWidgets import QApplication, QMessageBox

from core.database import ClipboardItem, DB

logger = logging.getLogger(__name__)


class ClipboardManager(QObject):
    content_changed = pyqtSignal(object)

    def __init__(self, max_items=100):
        super().__init__()
        self.max_items = max_items
        self.items = []
        self.favorite_items = []
        self.db = DB()

        # 检查 macOS 权限
        if platform.system() == 'Darwin':
            self._check_macos_permissions()

        self.clipboard = QApplication.clipboard()

        self.clipboard.dataChanged.connect(self._on_clipboard_change)
        self._load_from_db()

    def _on_clipboard_change(self):
        mime_data = self.clipboard.mimeData()
        if not mime_data:
            return

        formats = []
        try:
            formats = mime_data.formats()
        except Exception:
            logger.exception("Failed to read clipboard MIME formats")

        item = None
        try:
            if mime_data.hasImage():
                image = mime_data.imageData()
                if image:
                    buffer = QBuffer()
                    buffer.open(QBuffer.OpenModeFlag.WriteOnly)
                    try:
                        if image.save(buffer, "PNG"):
                            content = buffer.data().toBase64().data().decode()
                            item = ClipboardItem(content=content, content_type="image")
                    finally:
                        buffer.close()
            elif mime_data.hasUrls():
                urls = mime_data.urls()
                if urls:
                    valid_urls = [url.toString() for url in urls if url.isValid()]
                    if valid_urls:
                        item = ClipboardItem(
                            content="\n".join(valid_urls),
                            content_type="url",
                        )
            elif "com.apple.pasteboard.promised-file-url" in formats:
                promised_urls = mime_data.data("com.apple.pasteboard.promised-file-url")
                if promised_urls:
                    content = promised_urls.data().decode("utf-8", errors="ignore")
                    if content:
                        item = ClipboardItem(
                            content=content,
                            content_type="file-promise",
                        )
            elif mime_data.hasText():
                content = mime_data.text()
                if content and content.strip():
                    if "e" in content.lower():
                        try:
                            num = float(content)
                            content = f"{num:.10f}".rstrip("0").rstrip(".")
                        except ValueError:
                            pass
                    item = ClipboardItem(content=content, content_type="text")
            else:
                for mime_format in formats:
                    if mime_format in {"text/plain", "image/png"}:
                        continue
                    data = mime_data.data(mime_format)
                    if data and len(data) < 1024 * 1024:
                        item = ClipboardItem(
                            content=str(
                                {"mime_type": mime_format, "data": "binary_data"}
                            ),
                            content_type="binary",
                        )
                        break
        except Exception:
            logger.exception("Failed to process clipboard content")
            return

        if not item:
            return

        for existing in self.items:
            if (
                existing.content == item.content
                and existing.content_type == item.content_type
            ):
                existing.timestamp = datetime.now()
                self._update_in_db(existing)
                self.items.remove(existing)
                self.items.insert(0, existing)
                self.content_changed.emit(existing)
                return

        item.id = int(time.time() * 1000)
        self.items.insert(0, item)

        while len(self.items) > self.max_items:
            last_item = self.items.pop()
            if not last_item.pinned:
                self._remove_from_db(last_item.id)

        try:
            self._save_to_db(item)
        except Exception:
            logger.exception("Failed to persist clipboard item")
        self.content_changed.emit(item)

    def _load_from_db(self):
        """从数据库加载所有剪贴板内容"""
        self.items = self.db.load_items()
        self.favorite_items = self.db.load_favorites()

    def _save_to_db(self, item):
        """保存新的剪贴板内容到数据库"""
        self.db.save_item(item)

    def _update_in_db(self, item):
        """更新数据库中的剪贴板内容"""
        self.db.update_item(item)

    def _remove_from_db(self, item_id):
        """从数据库中删除剪贴板内容"""
        self.db.remove_item(item_id)

    def search(self, query, tags=None):
        results = []
        for item in self.items:
            content = item.content.lower()
            if query.lower() in content:
                if tags:
                    if any(tag in item.tags for tag in tags):
                        results.append(item)
                else:
                    results.append(item)
        return results

    def pin_item(self, item_id):
        for item in self.items:
            if item.id == item_id:
                item.pinned = True
                self._update_in_db(item)
                break

    def touch_item(self, item_id: int) -> Optional[ClipboardItem]:
        for index, item in enumerate(self.items):
            if item.id != item_id:
                continue

            item.timestamp = datetime.now()
            self._update_in_db(item)

            self.items.pop(index)
            pinned_count = sum(1 for current in self.items if current.pinned)
            if item.pinned:
                self.items.insert(0, item)
            else:
                self.items.insert(pinned_count, item)
            return item
        return None

    def add_favorite(self, item_id, tag):
        """添加收藏项"""
        if not tag or len(tag) > 20:
            return
        self.db.save_favorite(item_id, tag)
        self._load_from_db()

    def _check_macos_permissions(self):
        """检查 macOS 剪贴板权限"""
        try:
            # 尝试访问剪贴板，这会触发系统权限请求
            test_clipboard = QApplication.clipboard()
            _ = test_clipboard.text()
        except Exception:
            QMessageBox.warning(
                None,
                "权限请求",
                "请在系统偏好设置中允许应用访问剪贴板。\n"
                "路径：系统偏好设置 -> 安全性与隐私 -> 隐私 -> 剪贴板"
            )

    # 暂时用不到
    def remove_favorite_by_id(self, item_id):
        """通过标签删除收藏项"""
        self.db.remove_favorite(item_id)
        # 更新内存中的数据
        self._load_from_db()

    def update_favorite_tag(self, item_id, new_tag):
        """更新收藏标签
        Args:
            item_id: 要更新的项目ID
            new_tag: 新的标签内容
        """
        self.db.update_favorite_tag_by_id(item_id, new_tag)
        self._load_from_db()

    def add_mfa_code(self, name, secret, issuer):
        self.db.add_code(name, secret, issuer)
