import platform
import time
from datetime import datetime

from PyQt6.QtCore import QBuffer, QObject, pyqtSignal, QTimer
from PyQt6.QtWidgets import QApplication, QMessageBox

from core.database import ClipboardItem, DB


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
        try:
            mime_data = self.clipboard.mimeData()
            if not mime_data:
                return

            if mime_data.hasImage():
                try:
                    current_image = mime_data.imageData()
                    if current_image and current_image != self.last_image:
                        self.last_image = current_image
                        self._on_clipboard_change()
                except Exception as e:
                    print(f"处理图片时出错: {str(e)}")
            elif mime_data.hasText():
                try:
                    current_text = self.clipboard.text()
                    if current_text and current_text != self.last_text:
                        self.last_text = current_text
                        self._on_clipboard_change()
                except Exception as e:
                    print(f"处理文本时出错: {str(e)}")
        except Exception as e:
            print(f"检查剪贴板出错: {str(e)}")

    def _on_clipboard_change(self):
        try:
            clipboard = self.clipboard
            mime_data = clipboard.mimeData()
            if not mime_data:
                return

            # 获取所有可用的格式
            try:
                formats = mime_data.formats()
            except Exception as e:
                print(f"获取MIME格式出错: {str(e)}")
                formats = []

            item = None

            # 处理图片
            if mime_data.hasImage():
                try:
                    image = mime_data.imageData()
                    if image:
                        buffer = QBuffer()
                        buffer.open(QBuffer.OpenModeFlag.WriteOnly)
                        if image.save(buffer, "PNG"):
                            content = buffer.data().toBase64().data().decode()
                            item = ClipboardItem(content=content, content_type="image")
                        buffer.close()
                except Exception as e:
                    print(f"处理图片数据出错: {str(e)}")

            # 处理文件或目录链接
            elif mime_data.hasUrls():
                try:
                    urls = mime_data.urls()
                    if urls:
                        valid_urls = [url.toString() for url in urls if url.isValid()]
                        if valid_urls:
                            content = "\n".join(valid_urls)
                            item = ClipboardItem(content=content, content_type="url")
                except Exception as e:
                    print(f"处理URL数据出错: {str(e)}")

            # 处理 macOS 特有的文件引用
            elif "com.apple.pasteboard.promised-file-url" in formats:
                try:
                    promised_urls = mime_data.data("com.apple.pasteboard.promised-file-url")
                    if promised_urls:
                        try:
                            content = promised_urls.data().decode('utf-8', errors='ignore')
                            if content:
                                item = ClipboardItem(content=content, content_type="file-promise")
                        except Exception as e:
                            print(f"处理文件引用出错: {str(e)}")
                except Exception as e:
                    print(f"获取文件引用数据出错: {str(e)}")

            # 处理文本
            elif mime_data.hasText():
                try:
                    content = mime_data.text()
                    if content and content.strip():
                        # 尝试转换科学计数法
                        try:
                            if 'e' in content.lower():
                                num = float(content)
                                content = f"{num:.10f}".rstrip('0').rstrip('.')
                        except ValueError:
                            pass

                        item = ClipboardItem(content=content, content_type="text")
                except Exception as e:
                    print(f"处理文本数据出错: {str(e)}")

            # 处理其他 MIME 类型
            else:
                for format in formats:
                    if format not in ["text/plain", "image/png"]:
                        try:
                            data = mime_data.data(format)
                            if data and len(data) < 1024 * 1024:  # 限制大小为1MB
                                content = {
                                    "mime_type": format,
                                    "data": "binary_data"  # 不存储实际二进制数据，只记录类型
                                }
                                item = ClipboardItem(content=str(content), content_type="binary")
                                break
                        except Exception as e:
                            print(f"处理MIME类型 {format} 出错: {str(e)}")
                            continue

            # 如果没有成功创建项目，直接返回
            if not item:
                return

            # 检查重复
            try:
                for existing in self.items:
                    if (existing.content == item.content and
                            existing.content_type == item.content_type):
                        # 更新时间戳
                        existing.timestamp = datetime.now()
                        self._update_in_db(existing)
                        # 移动到列表顶部
                        self.items.remove(existing)
                        self.items.insert(0, existing)
                        self.content_changed.emit(existing)
                        return
            except Exception as e:
                print(f"检查重复项出错: {str(e)}")

            # 生成唯一ID并保存
            try:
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
                print(f"保存失败: {str(e)}")

        except Exception as e:
            print(f"剪贴板访问出错: {str(e)}")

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

    def add_favorite(self, item_id, tag):
        """添加收藏项"""
        if not tag or len(tag) > 20:
            return
        # for item in self.items:
        #     if item.id == item_id:
        #         # if tag not in item.tags:
        #         # item.tags.append(tag)
        #         item.tags = tag
        #         self.db.update_item(item)
        #         # break
        self.db.save_favorite(item_id, tag)
        self._load_from_db()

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
        # for item in self.items:
        #     print(f'item_id {item_id}, itemid {item.id}')
        #     if item.id == item_id:
        #         item.tags = new_tag
        #         self._update_in_db(item)
        #         break
        self.db.update_favorite_tag_by_id(item_id, new_tag)
        self._load_from_db()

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

    # def remove_tag(self, item_id):
    #     """移除项目的标签"""
    #     for item in self.items:
    #         if item.id == item_id:
    #             item.tags = None  # 将标签设置为None
    #             self._update_in_db(item)  # 更新数据库
    #             break

    def add_mfa_code(self, name, secret, issuer):
        self.db.add_code(name, secret, issuer)
