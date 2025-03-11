import time

from PyQt6.QtCore import QBuffer, QObject, pyqtSignal, QTimer
from PyQt6.QtWidgets import QApplication, QMessageBox
import platform

from core.database import ClipboardItem, DB


class ClipboardManager(QObject):
    content_changed = pyqtSignal(object)

    def __init__(self, max_items=100):
        super().__init__()
        self.max_items = max_items
        self.items = []
        self.db = DB()
        
        # 检查 macOS 权限
        if platform.system() == 'Darwin':
            self._check_macos_permissions()
            
        self.clipboard = QApplication.clipboard()
        
        # 创建定时器进行轮询
        self.timer = QTimer(self)
        self.timer.timeout.connect(self._check_clipboard)
        self.timer.start(1000)  # 每秒检查一次
        
        # 保存最后一次的内容用于比较
        self.last_text = self.clipboard.text()
        self.last_image = None
        if self.clipboard.mimeData().hasImage():
            self.last_image = self.clipboard.mimeData().imageData()
        
        # 同时保持原有的信号连接
        self.clipboard.dataChanged.connect(self._on_clipboard_change)
        self._load_from_db()

    def _check_clipboard(self):
        """定时检查剪贴板内容变化"""
        mime_data = self.clipboard.mimeData()
        
        if mime_data.hasImage():
            current_image = mime_data.imageData()
            if current_image != self.last_image:
                self.last_image = current_image
                self._on_clipboard_change()
        elif mime_data.hasText():
            current_text = self.clipboard.text()
            if current_text != self.last_text:
                self.last_text = current_text
                self._on_clipboard_change()

    def _on_clipboard_change(self):
        clipboard = self.clipboard
        mime_data = clipboard.mimeData()

        try:
            if mime_data.hasImage():
                image = mime_data.imageData()
                buffer = QBuffer()
                buffer.open(QBuffer.OpenModeFlag.WriteOnly)
                image.save(buffer, "PNG")
                content = buffer.data().toBase64().data().decode()
                item = ClipboardItem(content=content, content_type="image")
            elif mime_data.hasText():
                content = mime_data.text()
                # 忽略空内容
                if not content.strip():
                    return
                item = ClipboardItem(content=content, content_type="text")
            else:
                return

            # 检查重复
            for existing in self.items:
                if (existing.content == item.content and
                        existing.content_type == item.content_type):
                    return

            # 生成唯一ID
            item.id = int(time.time() * 1000)
            self.items.insert(0, item)

            # 保持最大数量限制
            while len(self.items) > self.max_items:
                last_item = self.items.pop()
                if not last_item.pinned:
                    self._remove_from_db(last_item.id)

            # 保存到数据库
            self._save_to_db(item)
            # 发送变更信号
            self.content_changed.emit(item)

        except Exception as e:
            print(f"剪贴板内容处理错误: {str(e)}")

    def _load_from_db(self):
        """从数据库加载所有剪贴板内容"""
        self.items = self.db.load_items()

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

    def add_tag(self, item_id, tag):
        for item in self.items:
            if item.id == item_id and tag not in item.tags:
                item.tags.append(tag)
                self._update_in_db(item)
                break

    def _check_macos_permissions(self):
        """检查 macOS 剪贴板权限"""
        try:
            # 尝试访问剪贴板，这会触发系统权限请求
            test_clipboard = QApplication.clipboard()
            _ = test_clipboard.text()
        except Exception as e:
            QMessageBox.warning(
                None,
                "权限请求",
                "请在系统偏好设置中允许应用访问剪贴板。\n"
                "路径：系统偏好设置 -> 安全性与隐私 -> 隐私 -> 剪贴板"
            )
