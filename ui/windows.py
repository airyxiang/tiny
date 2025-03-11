import base64

from PyQt6.QtCore import Qt, QSize, QMimeData
from PyQt6.QtGui import QAction, QPixmap, QDrag, QIcon, QPainter, QSyntaxHighlighter, QTextCharFormat, \
    QColor
from PyQt6.QtWidgets import (
    QMainWindow, QWidget, QVBoxLayout, QListWidget, QListWidgetItem, QMenu,
    QInputDialog, QApplication, QHBoxLayout, QFrame, QLineEdit, QLabel, QGridLayout, QScrollArea, QPushButton,
    QPlainTextEdit
)

from ui.title_bar import CustomTitleBar


class DraggableListWidget(QListWidget):
    def __init__(self, parent=None):
        super().__init__(parent)
        self.setDragEnabled(True)
        self.setAcceptDrops(True)
        self.setDragDropMode(QListWidget.DragDropMode.DragDrop)

    def startDrag(self, supportedActions):
        item = self.currentItem()
        if item:
            mimeData = QMimeData()
            mimeData.setText(item.text())
            drag = QDrag(self)
            drag.setMimeData(mimeData)
            drag.exec(Qt.DropAction.CopyAction)


class CalculatorWidget(QWidget):
    def __init__(self, parent=None):
        super().__init__(parent)
        self.init_ui()
        # 监听剪贴板
        self.clipboard = QApplication.clipboard()
        self.clipboard.dataChanged.connect(self.on_clipboard_change)

    def init_ui(self):
        main_layout = QHBoxLayout()

        # 左侧进制转换显示区域
        conversion_container = QWidget()
        conversion_layout = QGridLayout(conversion_container)
        conversion_layout.setSpacing(10)

        bases = ['Binary', 'Octal', 'Decimal', 'Hex', 'Bytes', 'Evm', 'Tron']
        self.base_displays = {}
        for i, base in enumerate(bases):
            label = QLabel(base)
            label.setStyleSheet("color: white;qproperty-alignment: AlignCenter;")
            value_display = QLineEdit()
            value_display.setReadOnly(True)
            value_display.setStyleSheet("""
                background: rgba(0, 0, 0, 100);
                border: 1px solid #555;
                border-radius: 5px;
                padding: 5px;
                color: #00ff00;
            """)
            conversion_layout.addWidget(label, i, 0)
            conversion_layout.addWidget(value_display, i, 1)
            self.base_displays[base] = value_display

        # 右侧计算器区域
        calc_container = QWidget()
        calc_layout = QGridLayout(calc_container)
        calc_layout.setSpacing(5)

        # 在 CalculatorWidget 的 init_ui 方法中
        self.result_display = CodeEditor()
        self.result_display.setReadOnly(False)
        self.result_display.setMinimumHeight(200)
        # self.result_display.setAlignment(Qt.AlignmentFlag.AlignTop | Qt.AlignmentFlag.AlignLeft)

        # 创建一个容器来包装文本框和按钮
        input_container = QWidget()
        input_layout = QVBoxLayout(input_container)
        input_layout.setContentsMargins(0, 0, 0, 0)
        input_layout.setSpacing(0)
        input_container.setStyleSheet("""
            QWidget {
                background: transparent;
                border: none;
                border-radius: 0px;
                margin-top: 0px;
            }
        """)

        # 创建一个水平布局来放置文本框
        text_container = QWidget()
        text_layout = QHBoxLayout(text_container)
        text_layout.setContentsMargins(0, 0, 0, 0)
        text_layout.setSpacing(0)  # 确保文本框容器内也没有间距
        text_layout.addWidget(self.result_display)

        # 创建按钮容器
        button_container = QWidget()
        button_layout = QHBoxLayout(button_container)
        button_layout.setContentsMargins(0, 0, 0, 0)
        button_layout.setSpacing(2)  # 减小按钮间距
        button_layout.addStretch()
        button_container.setFixedHeight(25)  # 设置容器高度为15
        button_container.setStyleSheet("""
            QWidget {
                background: transparent;
                border: none;
                margin: 0px;
            }
        """)

        wrap_button = QPushButton()
        wrap_button.setIcon(QIcon.fromTheme("format-justify-fill"))
        wrap_button.setFixedSize(20, 20)  # 调整按钮大小
        wrap_button.setIconSize(QSize(20, 20))  # 调整图标大小
        wrap_button.setCheckable(True)
        wrap_button.clicked.connect(self.toggle_word_wrap)

        copy_button = QPushButton()
        copy_button.setIcon(QIcon.fromTheme("edit-copy"))
        copy_button.setFixedSize(20, 20)  # 调整按钮大小
        copy_button.setIconSize(QSize(20, 20))  # 调整图标大小
        copy_button.clicked.connect(self.copy_text)

        clear_button = QPushButton()
        clear_button.setIcon(QIcon.fromTheme("edit-clear"))
        clear_button.setFixedSize(20, 20)  # 调整按钮大小
        clear_button.setIconSize(QSize(20, 20))  # 调整图标大小
        clear_button.clicked.connect(lambda: self.result_display.clear())

        # 设置按钮样式
        button_style = """
            QPushButton {
                background: transparent;
                border: none;
                border-radius: 2px;
                padding: 2px;
                margin: 5px;
                min-width: 15px;
                min-height: 15px;
                max-width: 15px;
                max-height: 15px;
            }
            QPushButton:hover {
                background: rgba(255, 255, 255, 30);
            }
            QPushButton:pressed {
                background: rgba(255, 255, 255, 50);
            }
        """

        wrap_button.setStyleSheet(button_style)
        copy_button.setStyleSheet(button_style)
        clear_button.setStyleSheet(button_style)

        # 添加按钮到按钮容器
        button_layout.addWidget(wrap_button)
        button_layout.addWidget(copy_button)
        button_layout.addWidget(clear_button)

        # 将文本框和按钮容器添加到主容器
        input_layout.addWidget(text_container)
        input_layout.addWidget(button_container)

        stack_widget = QWidget()
        stack_widget.setLayout(QVBoxLayout())
        stack_widget.layout().setContentsMargins(0, 0, 0, 0)
        stack_widget.layout().addWidget(input_container)

        # 将整个容器添加到计算器布局
        calc_layout.addWidget(stack_widget, 0, 0, 5, 4)

        stack_widget.setLayout(QVBoxLayout())
        stack_widget.layout().setContentsMargins(0, 0, 0, 0)
        stack_widget.layout().addWidget(input_container)

        # 修改日期转换区域
        date_container = QWidget()
        date_layout = QHBoxLayout(date_container)

        # 时间戳显示
        timestamp_container = QWidget()
        timestamp_layout = QVBoxLayout(timestamp_container)
        timestamp_label = QLabel("Timestamp")
        # timestamp_label.setStyleSheet("color: white;")
        self.timestamp_display = QLineEdit()
        self.timestamp_display.setReadOnly(True)
        self.timestamp_display.setPlaceholderText("Unix timestamp")
        timestamp_layout.addWidget(timestamp_label)
        timestamp_layout.addWidget(self.timestamp_display)

        # UTC时间显示
        utc_container = QWidget()
        utc_layout = QVBoxLayout(utc_container)
        utc_label = QLabel("UTC Time")
        # utc_label.setStyleSheet("color: white;")
        self.utc_display = QLineEdit()
        self.utc_display.setReadOnly(True)
        self.utc_display.setPlaceholderText("YYYY-MM-DD HH:MM:SS")
        utc_layout.addWidget(utc_label)
        utc_layout.addWidget(self.utc_display)

        date_layout.setContentsMargins(0, 0, 0, 0)
        date_layout.addWidget(timestamp_container)
        date_layout.addWidget(utc_container)

        calc_layout.addWidget(date_container, 5, 0, 1, 4)

        # 设置左右区域的比例（1:1）
        main_layout.addWidget(conversion_container)
        main_layout.addWidget(calc_container)
        main_layout.setStretch(0, 1)  # 左侧占比
        main_layout.setStretch(1, 1)  # 右侧占比

        self.setLayout(main_layout)

    def on_clipboard_change(self):
        text = self.clipboard.text()
        if not text:
            return

        # 清空所有显示区域
        for display in self.base_displays.values():
            display.clear()
        self.timestamp_display.clear()
        self.utc_display.clear()

        # 尝试进行进制转换
        try:
            # 移除所有空白字符和前缀
            clean_text = text.strip().lower()
            if clean_text.startswith('0x'):
                num = int(clean_text, 16)
            elif clean_text.startswith('0b'):
                num = int(clean_text, 2)
            elif clean_text.startswith('0o'):
                num = int(clean_text, 8)
            else:
                num = int(clean_text)
            # 更新所有进制显示
            self.update_base_displays(num)
        except ValueError:
            pass

        # 尝试解析时间戳
        try:
            timestamp = float(text.strip())
            # 添加时间戳长度检查
            timestamp_str = str(int(timestamp))
            if len(timestamp_str) <= 13:  # 只处理13位以内的时间戳
                # 如果是13位毫秒时间戳，转换为秒级
                if len(timestamp_str) == 13:
                    timestamp = timestamp / 1000
                self.update_time_displays(timestamp)
        except ValueError:
            pass

        # 尝试解析日期字符串
        try:
            from datetime import datetime
            import time

            # 尝试多种常见日期格式
            formats = [
                "%Y-%m-%d %H:%M:%S",
                "%Y/%m/%d %H:%M:%S",
                "%Y-%m-%d",
                "%Y/%m/%d"
            ]

            for fmt in formats:
                try:
                    dt = datetime.strptime(text.strip(), fmt)
                    timestamp = dt.timestamp()
                    self.update_time_displays(timestamp)
                    return
                except ValueError:
                    continue
        except Exception:
            pass

    def update_time_displays(self, timestamp):
        from datetime import datetime

        # 更新时间戳显示
        self.timestamp_display.setText(str(int(timestamp)))

        # 更新UTC时间显示
        dt = datetime.fromtimestamp(timestamp)
        self.utc_display.setText(dt.strftime("%Y-%m-%d %H:%M:%S"))

    def update_base_displays(self, num):
        """更新所有进制显示"""
        try:
            # 二进制显示
            self.base_displays['Binary'].setText(bin(num)[2:])  # 移除 '0b' 前缀

            # 八进制显示
            self.base_displays['Octal'].setText(oct(num)[2:])  # 移除 '0o' 前缀

            # 十进制显示
            self.base_displays['Decimal'].setText(str(num))

            # 十六进制显示
            self.base_displays['Hex'].setText(hex(num)[2:].upper())  # 移除 '0x' 前缀并转为大写
        except Exception as e:
            # 如果转换过程出错，清空所有显示
            for display in self.base_displays.values():
                display.clear()

    def toggle_word_wrap(self):
        current_mode = self.result_display.lineWrapMode()
        if current_mode == QPlainTextEdit.LineWrapMode.NoWrap:
            self.result_display.setLineWrapMode(QPlainTextEdit.LineWrapMode.WidgetWidth)
        else:
            self.result_display.setLineWrapMode(QPlainTextEdit.LineWrapMode.NoWrap)

    def copy_text(self):
        # Update to use toPlainText() instead of text()
        text = self.result_display.toPlainText()
        if text:
            clipboard = QApplication.clipboard()
            clipboard.setText(text)


class ClipboardGUI(QMainWindow):
    def __init__(self, clipboard_manager):
        super().__init__()
        self.clipboard_manager = clipboard_manager
        self.clipboard_manager.content_changed.connect(self.update_list)
        self.init_ui()
        self.old_pos = None
        self.is_top = False  # 初始化为非置顶状态

        # 设置窗口属性，允许在失去焦点时继续运行
        self.setAttribute(Qt.WidgetAttribute.WA_QuitOnClose, False)
        self.setAttribute(Qt.WidgetAttribute.WA_MacAlwaysShowToolWindow, True)

        # 修改窗口标志，移除默认的置顶标志
        self.setWindowFlags(
            Qt.WindowType.Window |
            Qt.WindowType.FramelessWindowHint |
            Qt.WindowType.Tool
        )

        # 确保剪贴板监听器始终运行
        QApplication.instance().clipboard().dataChanged.connect(self.clipboard_manager._on_clipboard_change)
        self.update_list()

    def toggle_window_top(self):
        self.is_top = not self.is_top  # 切换状态
        if self.is_top:
            self.setWindowFlags(self.windowFlags() | Qt.WindowType.WindowStaysOnTopHint)
            self.title_bar.pin_button.setStyleSheet("""
                QPushButton {
                    background: rgba(255, 255, 255, 30);
                    color: red;
                    border: 10px;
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
                    border: 10px;
                    width: 20px;
                    height: 20px;
                }
                QPushButton:hover {
                    background: rgba(255, 255, 255, 30);
                }
            """)
        self.show()  # 重新显示窗口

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
        bg_layout.setContentsMargins(10, 10, 10, 10)

        # 添加自定义标题栏
        self.title_bar = CustomTitleBar(self)
        bg_layout.addWidget(self.title_bar)

        # 搜索框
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
                margin: 5px;
            }
        """)
        # bg_layout.addWidget(self.search_input)

        # 中间区域容器
        middle_container = QWidget()
        middle_layout = QHBoxLayout(middle_container)

        # 左侧剪贴板列表
        clipboard_container = QWidget()
        clipboard_layout = QHBoxLayout(clipboard_container)

        self.list_widget = DraggableListWidget()
        self.list_widget.setStyleSheet("""
            QListWidget {
                background: rgba(0, 0, 0, 50);
                border: 1px solid rgba(255, 255, 255, 50);
                border-radius: 5px;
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
        self.list_widget.itemClicked.connect(self.show_item_content)  # 添加点击事件处理
        self.list_widget.itemDoubleClicked.connect(self.copy_item_to_clipboard)
        clipboard_layout.addWidget(self.list_widget)

        # # 右侧按钮栏
        # button_container = QWidget()
        # button_layout = QVBoxLayout(button_container)
        # button_layout.setSpacing(5)

        # self.pin_button = QPushButton('📌')
        # self.star_button = QPushButton('⭐')
        # self.tag_button = QPushButton('🏷️')
        #
        # for btn in [self.pin_button, self.star_button, self.tag_button]:
        #     btn.setFixedSize(30, 30)
        #     btn.setStyleSheet("""
        #         QPushButton {
        #             background: rgba(255, 255, 255, 30);
        #             border-radius: 15px;
        #             color: white;
        #             font-size: 16px;
        #         }
        #         QPushButton:hover {
        #             background: rgba(255, 255, 255, 60);
        #         }
        #     """)
        #     button_layout.addWidget(btn)
        #
        # button_layout.addStretch()
        # clipboard_layout.addWidget(button_container)

        # 右侧区域
        right_container = QWidget()
        right_layout = QVBoxLayout(right_container)

        right_layout.addWidget(self.search_input)

        # MFA 区域
        mfa_label = QLabel("MFA")
        mfa_label.setStyleSheet("color: white;")
        right_layout.addWidget(mfa_label)

        # 创建滚动区域
        scroll_area = QScrollArea()
        scroll_area.setWidgetResizable(True)
        scroll_area.setStyleSheet("""
            QScrollArea {
                background: transparent;
                border: none;
            }
            QScrollBar:vertical {
                background: rgba(255, 255, 255, 30);
                width: 10px;
                border-radius: 5px;
            }
            QScrollBar::handle:vertical {
                background: rgba(255, 255, 255, 60);
                border-radius: 5px;
                min-height: 20px;
            }
            QScrollBar::add-line:vertical, QScrollBar::sub-line:vertical {
                height: 0px;
            }
        """)

        # 修改 MFA 显示区域
        mfa_container = QWidget()
        mfa_layout = QGridLayout(mfa_container)
        mfa_layout.setSpacing(10)

        self.mfa_displays = {}
        self.mfa_list = QWidget()
        self.mfa_list.setStyleSheet("""
            QWidget {
                background: rgba(0, 0, 0, 50);
                border: 1px solid rgba(255, 255, 255, 50);
                border-radius: 5px;
                padding: 5px;
            }
            QLabel {
                color: white;
                background: transparent;
                border: none;
            }
            QLineEdit {
                background: rgba(0, 0, 0, 100);
                border: 1px solid #555;
                border-radius: 5px;
                padding: 5px;
                color: #00ff00;
                font-family: monospace;
            }
        """)

        scroll_area.setWidget(self.mfa_list)
        right_layout.addWidget(scroll_area)

        # 收藏区域
        favorites_label = QLabel("Favorites")
        favorites_label.setStyleSheet("color: white;")
        right_layout.addWidget(favorites_label)

        self.favorites_list = QListWidget()
        self.favorites_list.setStyleSheet(self.mfa_list.styleSheet())
        right_layout.addWidget(self.favorites_list)

        # 添加到中间布局
        middle_layout.addWidget(clipboard_container, 7)
        middle_layout.addWidget(right_container, 3)

        bg_layout.addWidget(middle_container)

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
            }
            QPushButton:hover {
                background: rgba(255, 255, 255, 30);
            }
            QWidget {
                background: transparent;
            }
        """)

        # 设置背景框架的样式
        background.setStyleSheet("""
            QFrame#background {
                background: qlineargradient(x1:0, y1:0, x2:1, y2:1,
                    stop:0 rgba(40, 40, 40, 230),
                    stop:1 rgba(80, 80, 80, 230));
                border-radius: 10px;
            }
        """)

        # 底部计算器区域
        self.calculator = CalculatorWidget()
        self.calculator.setStyleSheet("""
            QWidget {
                background: rgba(255, 255, 255, 20);
                border-radius: 10px;
                color: white;
            }
            QPushButton {
                background: rgba(255, 255, 255, 30);
                border-radius: 5px;
                min-height: 30px;
                font-size: 14px;
            }
            QPushButton:hover {
                background: rgba(255, 255, 255, 50);
            }
            QLineEdit {
                background: rgba(0, 0, 0, 100);
                border: 1px solid #555;
                border-radius: 5px;
                padding: 5px;
                color: #00ff00;
            }
            QComboBox {
                background: rgba(255, 255, 255, 30);
                border: 1px solid #555;
                border-radius: 5px;
                padding: 5px;
            }
        """)
        bg_layout.addWidget(self.calculator)

        main_layout.addWidget(background)

        # 设置窗口大小和位置
        self.setFixedSize(1200, 800)
        screen = self.screen().geometry()
        x = (screen.width() - self.width()) // 2
        y = (screen.height() - self.height()) // 2
        self.move(x, y)

    def copy_item_to_clipboard(self, item):
        clipboard = QApplication.clipboard()
        clipboard.setText(item.text())

        # self.list_widget.setContextMenuPolicy(Qt.ContextMenuPolicy.CustomContextMenu)
        # self.list_widget.customContextMenuRequested.connect(self.show_context_menu)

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

    def hideEvent(self, event):
        event.ignore()
        self.hide()
        # 确保窗口隐藏时继续监听剪贴板
        self.clipboard_manager._on_clipboard_change()

    def show_item_content(self, item):
        """在右侧文本编辑区域显示选中项的完整内容"""
        item_id = item.data(Qt.ItemDataRole.UserRole)
        for clipboard_item in self.clipboard_manager.items:
            if clipboard_item.id == item_id:
                if clipboard_item.content_type == "text":
                    self.calculator.result_display.setPlainText(clipboard_item.content)
                else:  # image
                    self.calculator.result_display.setPlainText("[图片内容]")
                break


class LineNumberHighlighter(QSyntaxHighlighter):
    def __init__(self, editor):
        super().__init__(editor.document())
        self.editor = editor
        self.line_format = QTextCharFormat()
        self.line_format.setBackground(Qt.GlobalColor.lightGray)
        self.line_format.setForeground(Qt.GlobalColor.black)


class CodeEditor(QPlainTextEdit):
    def __init__(self, parent=None):
        super().__init__(parent)
        self.line_number_area = LineNumberArea(self)
        self.blockCountChanged.connect(self.updateLineNumberAreaWidth)
        self.updateRequest.connect(self.updateLineNumberArea)
        self.updateLineNumberAreaWidth()

        self.setLineWrapMode(QPlainTextEdit.LineWrapMode.WidgetWidth)
        self.document().setDocumentMargin(0)

        self.setStyleSheet("""
            QPlainTextEdit {
                background-color: #2b2b2b;
                color: #ffffff;
                border: none;
                selection-background-color: #214283;
                font-family: "Menlo", monospace;
                font-size: 12px;
            }
        """)

    def lineNumberAreaWidth(self):
        digits = len(str(max(1, self.blockCount())))
        space = 10 + self.fontMetrics().horizontalAdvance('9') * digits
        return space

    def updateLineNumberAreaWidth(self):
        self.setViewportMargins(self.lineNumberAreaWidth(), 0, 0, 0)

    def updateLineNumberArea(self, rect, dy):
        if dy:
            self.line_number_area.scroll(0, dy)
        else:
            self.line_number_area.update(0, rect.y(), self.line_number_area.width(), rect.height())
        if rect.contains(self.viewport().rect()):
            self.updateLineNumberAreaWidth()

    def resizeEvent(self, event):
        super().resizeEvent(event)
        cr = self.contentsRect()
        self.line_number_area.setGeometry(cr.left(), cr.top(), self.lineNumberAreaWidth(), cr.height())

    def lineNumberAreaPaintEvent(self, event):
        painter = QPainter(self.line_number_area)
        painter.fillRect(event.rect(), QColor("#313335"))

        block = self.firstVisibleBlock()
        block_number = block.blockNumber()
        offset = self.contentOffset()
        top = self.blockBoundingGeometry(block).translated(offset).top()
        bottom = top + self.blockBoundingRect(block).height()

        while block.isValid() and top <= event.rect().bottom():
            if block.isVisible() and bottom >= event.rect().top():
                number = str(block_number + 1)
                painter.setPen(QColor("#787878"))
                painter.drawText(0, int(top), self.line_number_area.width(),
                                 self.fontMetrics().height(),
                                 Qt.AlignmentFlag.AlignCenter, number)
            block = block.next()
            top = bottom
            bottom = top + self.blockBoundingRect(block).height()
            block_number += 1


class LineNumberArea(QWidget):
    def __init__(self, editor):
        super().__init__(editor)
        self.editor = editor

    def sizeHint(self):
        return QSize(self.editor.lineNumberAreaWidth(), 0)

    def paintEvent(self, event):
        self.editor.lineNumberAreaPaintEvent(event)
