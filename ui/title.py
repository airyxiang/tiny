from PyQt6.QtCore import Qt
from PyQt6.QtWidgets import (
    QWidget, QHBoxLayout, QPushButton, QLabel, QSlider
)

from ui.styles import ADJUST_STYLE


class CustomTitleBar(QWidget):
    def __init__(self, parent=None):
        super().__init__(parent)
        self.setFixedHeight(30)
        layout = QHBoxLayout(self)
        layout.setContentsMargins(10, 0, 10, 0)

        # 系统控制按钮 (左侧)
        self.close_button = QPushButton("×")
        self.min_button = QPushButton("−")
        self.max_button = QPushButton("+")  # 新增最大化按钮

        # 设置按钮样式
        for btn in [self.close_button, self.min_button, self.max_button]:
            btn.setFixedSize(13, 13)
            btn.setStyleSheet("""
                QPushButton {
                    border: none;
                    border-radius: 6px;
                    color: rgba(0, 0, 0, 0);
                }
                QPushButton:hover {
                    color: #2a2a2a;
                }
            """)

        self.close_button.setStyleSheet(self.close_button.styleSheet() + "QPushButton { background-color: #FC5753; }")
        self.min_button.setStyleSheet(self.min_button.styleSheet() + "QPushButton { background-color: #FDBC40; }")
        self.max_button.setStyleSheet(self.max_button.styleSheet() + "QPushButton { background-color: #33C748; }")

        # 标题
        # self.title = QLabel("DevBox")
        # self.title.setStyleSheet("color: white;")

        # 添加透明度滑块和数值显示
        self.opacity_slider = QSlider(Qt.Orientation.Horizontal)
        self.opacity_slider.setRange(20, 100)  # 设置范围为20%-100%
        self.opacity_slider.setValue(80)  # 默认值为80%
        self.opacity_slider.setFixedWidth(200)  # 设置滑块宽度
        self.opacity_slider.setStyleSheet(ADJUST_STYLE)

        # 添加透明度数值显示标签
        self.opacity_value = QLabel("80%")
        self.opacity_value.setStyleSheet("color: white; min-width: 40px;")

        # 置顶按钮
        self.pin_button = QPushButton("📌")
        self.pin_button.setCheckable(True)
        self.pin_button.setObjectName("pinButton")

        # 布局排列
        layout.addWidget(self.close_button)
        # layout.addSpacing(2)  # 添加间距
        layout.addWidget(self.min_button)
        # layout.addSpacing(2)
        layout.addWidget(self.max_button)
        # layout.addSpacing(20)  # 添加更大的间距
        # layout.addWidget(self.title)
        layout.addStretch()
        layout.addWidget(self.opacity_slider)
        layout.addWidget(self.opacity_value)
        layout.addWidget(self.pin_button)

        # 信号连接
        self.opacity_slider.valueChanged.connect(self.update_opacity_value)
        self.opacity_slider.valueChanged.connect(self.parent().setOpacity)
        self.min_button.clicked.connect(self.parent().showMinimized)
        self.close_button.clicked.connect(self.parent().close)
        self.max_button.clicked.connect(self.parent().toggle_maximize)  # 添加最大化按钮事件
        self.pin_button.clicked.connect(self.parent().toggle_window_top)

    def update_opacity_value(self, value):
        """更新透明度数值显示"""
        self.opacity_value.setText(f"{value}%")
