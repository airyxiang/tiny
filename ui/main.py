import base64

from PyQt6.QtCore import Qt, QSize
from PyQt6.QtGui import QAction, QPixmap
from PyQt6.QtWidgets import (
    QMainWindow, QWidget, QVBoxLayout, QHBoxLayout, QLineEdit, QListWidget, QPushButton, QLabel, QListWidgetItem, QMenu,
    QFrame, QInputDialog, QApplication
)


class CustomTitleBar(QWidget):
    def __init__(self, parent=None):
        super().__init__(parent)
        self.setFixedHeight(30)
        layout = QHBoxLayout(self)
        layout.setContentsMargins(10, 0, 10, 0)

        # 标题
        self.title = QLabel("Pannel")
        self.title.setStyleSheet("color: white;")

        # 控制按钮
        self.pin_button = QPushButton("📌")
        self.pin_button.setCheckable(True)
        self.pin_button.setObjectName("pinButton")  # 添加对象名
        self.min_button = QPushButton("－")
        self.close_button = QPushButton("×")

        # 在 CustomTitleBar 类的 __init__ 方法中，在控制按钮之前添加：
        # 添加二次认证码显示区域
        self.mfa_label = QLabel("")
        self.mfa_label.setStyleSheet("""
            QLabel {
                color: #00ff00;
                background: rgba(0, 0, 0, 100);
                border-radius: 5px;
                padding: 2px 8px;
                font-family: monospace;
                font-size: 14px;
            }
        """)

        layout.addWidget(self.title)
        layout.addStretch()
        layout.addWidget(self.mfa_label)
        layout.addWidget(self.pin_button)
        layout.addWidget(self.min_button)
        layout.addWidget(self.close_button)

        self.min_button.clicked.connect(self.parent().showMinimized)
        self.close_button.clicked.connect(self.parent().close)
        self.pin_button.clicked.connect(self.parent().toggle_window_top)  # 连接置顶功能


class ClipboardGUI(QMainWindow):
    def __init__(self, clipboard_manager):
        super().__init__()
        self.clipboard_manager = clipboard_manager
        self.clipboard_manager.content_changed.connect(self.update_list)
        self.init_ui()
        self.old_pos = None
        self.is_top = False

        # 设置窗口属性，允许在失去焦点时继续运行
        self.setAttribute(Qt.WidgetAttribute.WA_QuitOnClose, False)
        self.setAttribute(Qt.WidgetAttribute.WA_MacAlwaysShowToolWindow, True)

        # 添加以下窗口标志
        self.setWindowFlags(
            Qt.WindowType.Window |
            Qt.WindowType.WindowStaysOnTopHint |
            Qt.WindowType.FramelessWindowHint |
            Qt.WindowType.Tool
        )

        # 确保剪贴板监听器始终运行
        QApplication.instance().clipboard().dataChanged.connect(
            self.clipboard_manager._on_clipboard_change
        )

    def toggle_window_top(self):
        self.is_top = self.title_bar.pin_button.isChecked()
        if self.is_top:
            self.setWindowFlags(self.windowFlags() | Qt.WindowType.WindowStaysOnTopHint)
            self.title_bar.pin_button.setStyleSheet("""
                QPushButton {
                    background: rgba(255, 255, 255, 30);
                    color: red;
                    border: none;
                    width: 20px;
                    height: 20px;
                }
                QPushButton:hover {
                    background: rgba(255, 255, 255, 90);
                }
            """)
        else:
            self.setWindowFlags(self.windowFlags() & ~Qt.WindowType.WindowStaysOnTopHint)
            self.title_bar.pin_button.setStyleSheet("""
                QPushButton {
                    background: transparent;
                    color: white;
                    border: none;
                    width: 20px;
                    height: 20px;
                }
                QPushButton:hover {
                    background: rgba(255, 255, 255, 30);
                }
            """)
        self.show()

    def init_ui(self):
        # 设置窗口属性
        self.setWindowFlags(Qt.WindowType.FramelessWindowHint)
        self.setAttribute(Qt.WidgetAttribute.WA_TranslucentBackground)

        # 主容器
        container = QWidget()
        self.setCentralWidget(container)
        main_layout = QVBoxLayout(container)
        main_layout.setContentsMargins(0, 0, 0, 0)

        # 创建一个圆角背景框
        background = QFrame()
        background.setObjectName("background")
        bg_layout = QVBoxLayout(background)

        # 添加自定义标题栏
        self.title_bar = CustomTitleBar(self)
        bg_layout.addWidget(self.title_bar)

        # 内容区域
        content = QWidget()
        content_layout = QVBoxLayout(content)

        # 搜索框样式
        self.search_input = QLineEdit()
        self.search_input.setPlaceholderText('搜索内容或标签...')
        self.search_input.textChanged.connect(self.search_items)
        self.search_input.setStyleSheet("""
            QLineEdit {
                border: 1px solid #555;
                border-radius: 15px;
                padding: 5px 15px;
                background: rgba(255, 255, 255, 200);
                color: #333;
            }
        """)
        content_layout.addWidget(self.search_input)

        # 列表样式
        self.list_widget = QListWidget()
        self.list_widget.setStyleSheet("""
            QListWidget {
                background: transparent;
                border: none;
            }
            QListWidget::item {
                background: rgba(255, 255, 255, 180);
                border-radius: 5px;
                margin: 2px 5px;
                padding: 5px;
            }
            QListWidget::item:selected {
                background: rgba(0, 120, 215, 180);
                color: white;
            }
        """)
        self.list_widget.setContextMenuPolicy(Qt.ContextMenuPolicy.CustomContextMenu)
        self.list_widget.customContextMenuRequested.connect(self.show_context_menu)
        content_layout.addWidget(self.list_widget)

        bg_layout.addWidget(content)
        main_layout.addWidget(background)

        # 设置整体样式
        self.setStyleSheet("""
            #background {
                background: qlineargradient(x1:0, y1:0, x2:1, y2:1,
                    stop:0 rgba(40, 40, 40, 230),
                    stop:1 rgba(80, 80, 80, 230));
                border-radius: 10px;
            }
            QPushButton {
                background: transparent;
                color: white;
                border: none;
                width: 20px;
                height: 20px;
            }
            QPushButton:hover {
                background: rgba(255, 255, 255, 30);
            }
            #pinButton:checked {
                background: rgba(255, 255, 255, 30);
            }
            #pinButton:checked:hover {
                background: rgba(255, 255, 255, 50);
            }
        """)

        # 获取屏幕尺寸
        screen = self.screen().geometry()
        margin = 100  # 设置边距
        window_width = screen.width() - (margin * 2)
        window_height = screen.height() - (margin * 2)

        # 设置窗口大小
        self.setFixedSize(window_width, window_height)

        # 移动窗口到屏幕中心
        x = margin
        y = margin
        self.move(x, y)
        self.setGeometry(100, 100, 400, 600)
        self.setMinimumSize(300, 400)

        # 修改窗口大小和最小尺寸
        self.setFixedSize(1200, 700)  # 设置固定大小
        self.setMinimumSize(200, 40)  # 更新最小尺寸

        # 计算屏幕中心位置
        screen = self.screen().geometry()
        x = (screen.width() - self.width()) // 2
        y = (screen.height() - self.height()) // 2
        self.move(x, y)  # 移动窗口到屏幕中心

        self.list_widget.setContextMenuPolicy(Qt.ContextMenuPolicy.CustomContextMenu)
        self.list_widget.customContextMenuRequested.connect(self.show_context_menu)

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
        self.setWindowOpacity(opacity)

    def update_list(self):
        self.list_widget.clear()
        for item in self.clipboard_manager.items:
            list_item = QListWidgetItem()
            if item.content_type == "text":
                list_item.setText(item.content[:100] + "..." if len(item.content) > 100 else item.content)
            else:  # image
                img_data = base64.b64decode(item.content)
                pixmap = QPixmap()
                pixmap.loadFromData(img_data)
                list_item.setIcon(pixmap.scaled(QSize(50, 50), Qt.AspectRatioMode.KeepAspectRatio))
                list_item.setText("[图片]")

            if item.pinned:
                list_item.setBackground(Qt.GlobalColor.yellow)

            list_item.setData(Qt.ItemDataRole.UserRole, item.id)
            self.list_widget.addItem(list_item)

    def search_items(self):
        query = self.search_input.text()
        results = self.clipboard_manager.search(query)
        self.list_widget.clear()
        for item in results:
            list_item = QListWidgetItem()
            if item.content_type == "text":
                list_item.setText(item.content[:100] + "..." if len(item.content) > 100 else item.content)
            else:  # image
                img_data = base64.b64decode(item.content)
                pixmap = QPixmap()
                pixmap.loadFromData(img_data)
                list_item.setIcon(pixmap.scaled(QSize(50, 50), Qt.AspectRatioMode.KeepAspectRatio))
                list_item.setText("[图片]")

            if item.pinned:
                list_item.setBackground(Qt.GlobalColor.yellow)

            list_item.setData(Qt.ItemDataRole.UserRole, item.id)
            self.list_widget.addItem(list_item)

    def show_context_menu(self, position):
        menu = QMenu()
        item = self.list_widget.itemAt(position)
        if item:
            item_id = item.data(Qt.ItemDataRole.UserRole)

            copy_action = QAction("复制", self)
            copy_action.triggered.connect(lambda: self.copy_item(item_id))

            pin_action = QAction("置顶", self)
            pin_action.triggered.connect(lambda: self.pin_item(item_id))

            add_tag_action = QAction("添加标签", self)
            add_tag_action.triggered.connect(lambda: self.add_tag(item_id))

            menu.addAction(copy_action)
            menu.addAction(pin_action)
            menu.addAction(add_tag_action)

            menu.exec(self.list_widget.mapToGlobal(position))

    def copy_item(self, item_id):
        for item in self.clipboard_manager.items:
            if item.id == item_id:
                clipboard = QApplication.clipboard()
                if item.content_type == "text":
                    clipboard.setText(item.content)
                else:  # image
                    img_data = base64.b64decode(item.content)
                    pixmap = QPixmap()
                    pixmap.loadFromData(img_data)
                    clipboard.setPixmap(pixmap)
                break

    def pin_item(self, item_id):
        self.clipboard_manager.pin_item(item_id)
        self.update_list()

    def add_tag(self, item_id):
        tag, ok = QInputDialog.getText(
            self,
            '添加标签',
            '请输入标签名称:',
            text=''
        )
        if ok and tag:
            self.clipboard_manager.add_tag(item_id, tag)
            self.update_list()

    def closeEvent(self, event):
        # 关闭窗口时最小化到系统托盘而不是退出
        event.ignore()
        self.hide()
