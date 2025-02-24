import time
from datetime import datetime
from PyQt6.QtWidgets import QApplication
from PyQt6.QtGui import QImage
from PyQt6.QtCore import QBuffer, QByteArray, QObject, pyqtSignal
import sqlite3
import json

class ClipboardItem:
    def __init__(self, content, content_type, tags=None, pinned=False):
        self.id = None
        self.content = content
        self.content_type = content_type  # text/image
        self.timestamp = datetime.now()
        self.tags = tags or []
        self.pinned = pinned

    def to_dict(self):
        return {
            'id': self.id,
            'content': self.content,
            'content_type': self.content_type,
            'timestamp': self.timestamp.isoformat(),
            'tags': self.tags,
            'pinned': self.pinned
        }

class ClipboardManager(QObject):
    content_changed = pyqtSignal(ClipboardItem)

    def __init__(self, max_items=100):
        super().__init__()
        self.max_items = max_items
        self.items = []
        self.clipboard = QApplication.clipboard()
        self.clipboard.dataChanged.connect(self._on_clipboard_change)
        self._load_from_db()

    def _on_clipboard_change(self):
        clipboard = self.clipboard
        mime_data = clipboard.mimeData()

        if mime_data.hasImage():
            image = mime_data.imageData()
            buffer = QBuffer()
            buffer.open(QBuffer.OpenModeFlag.WriteOnly)
            image.save(buffer, "PNG")
            content = buffer.data().toBase64().data().decode()
            item = ClipboardItem(content, "image")
        elif mime_data.hasText():
            content = mime_data.text()
            item = ClipboardItem(content, "text")
        else:
            return

        self.add_item(item)

    def add_item(self, item):
        # 检查重复
        for existing in self.items:
            if (existing.content == item.content and 
                existing.content_type == item.content_type):
                return

        item.id = int(time.time() * 1000)
        self.items.insert(0, item)
        
        # 保持最大数量限制
        while len(self.items) > self.max_items:
            last_item = self.items.pop()
            if not last_item.pinned:
                self._remove_from_db(last_item.id)

        self._save_to_db(item)
        self.content_changed.emit(item)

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

    def add_tag(self, item_id, tag):
        for item in self.items:
            if item.id == item_id and tag not in item.tags:
                item.tags.append(tag)
                self._update_in_db(item)
                break

    def _load_from_db(self):
        # 从数据库加载内容的实现
        pass

    def _save_to_db(self, item):
        # 保存到数据库的实现
        pass

    def _update_in_db(self, item):
        # 更新数据库中的项目
        pass

    def _remove_from_db(self, item_id):
        # 从数据库中删除项目
        pass