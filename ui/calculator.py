import logging
import base64

from PyQt6.QtCore import Qt, QSize
from PyQt6.QtGui import QIcon, QPixmap, QImage
from PyQt6.QtWidgets import (
    QApplication,
    QGridLayout,
    QHBoxLayout,
    QLabel,
    QLineEdit,
    QPlainTextEdit,
    QPushButton,
    QVBoxLayout,
    QWidget,
)

from ui.editor import CodeEditor
from ui.styles import CONVERSION_STYLE, INPUT_STYLE, SMALL_BUTTON_STYLE

logger = logging.getLogger(__name__)


class CalculatorWidget(QWidget):
    def __init__(self, parent=None):
        super().__init__(parent)
        self.init_ui()
        # 获取剪贴板引用，但不再监听变化
        self.clipboard = QApplication.clipboard()
        # 移除这行，因为已经在main.py中设置了全局监听
        # self.clipboard.dataChanged.connect(self.on_clipboard_change)
        
        # 添加图片显示区域
        self.image_label = QLabel()
        self.image_label.setAlignment(Qt.AlignmentFlag.AlignCenter)
        self.image_label.setMinimumHeight(200)
        self.image_label.hide()  # 默认隐藏图片标签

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
            value_display.setStyleSheet(CONVERSION_STYLE)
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
        input_container.setStyleSheet(INPUT_STYLE)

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
        button_container.setFixedHeight(25)  # 设置容器高度为25
        button_container.setStyleSheet(INPUT_STYLE)

        # 统一创建按钮的方式
        def create_button(icon_name):
            button = QPushButton()
            button.setIcon(QIcon.fromTheme(icon_name))
            button.setFixedSize(20, 20)
            button.setIconSize(QSize(15, 15))
            button.setStyleSheet(SMALL_BUTTON_STYLE)
            return button

        # 使用统一的方法创建按钮
        wrap_button = create_button("format-justify-fill")
        wrap_button.setCheckable(True)
        wrap_button.clicked.connect(self.toggle_word_wrap)

        copy_button = create_button("edit-copy")
        copy_button.clicked.connect(self.copy_text)

        clear_button = create_button("edit-delete")
        clear_button.clicked.connect(lambda: self.result_display.clear())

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

        # 修改日期转换区域
        date_container = QWidget()
        date_layout = QHBoxLayout(date_container)

        # 时间戳显示
        timestamp_container = QWidget()
        timestamp_layout = QVBoxLayout(timestamp_container)
        timestamp_label = QLabel("Timestamp")
        timestamp_label.setStyleSheet("background-color: transparent;")
        self.timestamp_display = QLineEdit()
        self.timestamp_display.setReadOnly(True)
        self.timestamp_display.setPlaceholderText('UNIX Timestamp')
        timestamp_layout.addWidget(timestamp_label)
        timestamp_layout.addWidget(self.timestamp_display)

        # UTC时间显示
        utc_container = QWidget()
        utc_layout = QVBoxLayout(utc_container)
        utc_label = QLabel("UTC Time")
        utc_label.setStyleSheet("background-color: transparent;")
        self.utc_display = QLineEdit()
        self.utc_display.setReadOnly(True)
        self.utc_display.setPlaceholderText('YYYY-MM-DD hh:mm:ss')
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

    def update_from_clipboard(self, content=None, content_type=None):
        """从剪贴板更新显示内容，支持文本和图片"""
        if content is None:
            # 如果没有提供内容，则从剪贴板获取
            text = self.clipboard.text()
            if text:
                self.result_display.setPlainText(text)
                self.result_display.show()
                self.image_label.hide()
                self.on_clipboard_change(text)  # 处理进制转换等
            elif self.clipboard.mimeData().hasImage():
                self.display_image(self.clipboard.image())
                self.on_clipboard_change("")
        else:
            # 使用提供的内容
            if content_type == "image":
                # 解码Base64图片并显示
                try:
                    image_data = base64.b64decode(content)
                    pixmap = QPixmap()
                    pixmap.loadFromData(image_data)
                    self.display_image(pixmap)
                    self.on_clipboard_change("")
                except Exception:
                    logger.exception("Failed to decode image content")
                    self.result_display.setPlainText("无法显示图片内容")
                    self.result_display.show()
                    self.image_label.hide()
                    self.on_clipboard_change("")
            else:
                # 显示文本内容
                self.result_display.setPlainText(content)
                self.result_display.show()
                self.image_label.hide()
                # 尝试进行进制转换等
                self.on_clipboard_change(content)

    def display_image(self, pixmap):
        """显示图片"""
        if isinstance(pixmap, QImage):
            pixmap = QPixmap.fromImage(pixmap)
            
        # 调整图片大小以适应显示区域
        max_width = self.result_display.width()
        max_height = self.result_display.height()
        
        if pixmap.width() > max_width or pixmap.height() > max_height:
            pixmap = pixmap.scaled(max_width, max_height, 
                                  Qt.AspectRatioMode.KeepAspectRatio, 
                                  Qt.TransformationMode.SmoothTransformation)
        
        # 显示图片
        self.image_label.setPixmap(pixmap)
        self.image_label.show()
        self.result_display.hide()
        
        # 确保图片标签已添加到布局中并设置正确的大小策略
        if self.image_label.parent() is None:
            # 找到result_display的父容器
            parent_widget = self.result_display.parentWidget()
            if parent_widget and parent_widget.layout():
                # 设置图片标签的大小策略与文本编辑器相同
                self.image_label.setSizePolicy(self.result_display.sizePolicy())
                # 设置图片标签的最小/最大尺寸与文本编辑器相同
                self.image_label.setMinimumSize(self.result_display.minimumSize())
                self.image_label.setMaximumSize(self.result_display.maximumSize())
                # 将图片标签添加到布局中
                parent_widget.layout().addWidget(self.image_label)
        
        # 确保图片标签与文本编辑器使用相同的几何布局
        self.image_label.setGeometry(self.result_display.geometry())

    def on_clipboard_change(self, text=None):
        if text is None:
            text = self.clipboard.text()

        # 清空所有显示区域
        for display in self.base_displays.values():
            display.clear()
        self.timestamp_display.clear()
        self.utc_display.clear()

        if not text:
            return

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
            from datetime import datetime, timezone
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
                    timestamp = dt.replace(tzinfo=timezone.utc).timestamp()
                    self.update_time_displays(timestamp)
                    return
                except ValueError:
                    continue
        except Exception:
            pass

    def update_time_displays(self, timestamp):
        from datetime import datetime, timezone

        # 更新时间戳显示
        self.timestamp_display.setText(str(int(timestamp)))

        # 更新UTC时间显示
        dt = datetime.fromtimestamp(timestamp, timezone.utc)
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
