from PyQt6.QtCore import QSize
from PyQt6.QtGui import QIcon
from PyQt6.QtWidgets import QWidget, QVBoxLayout, QHBoxLayout, QLineEdit, QLabel, QGridLayout, QApplication, \
    QPushButton, QPlainTextEdit

from .editor import CodeEditor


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
