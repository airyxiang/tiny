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

        # 标题
        self.title = QLabel("DevBox")
        self.title.setStyleSheet("color: white;")

        # 添加透明度滑块和数值显示
        self.opacity_slider = QSlider(Qt.Orientation.Horizontal)
        self.opacity_slider.setRange(20, 100)  # 设置范围为20%-100%
        self.opacity_slider.setValue(80)  # 默认值为80%
        self.opacity_slider.setFixedWidth(200)  # 设置滑块宽度
        self.opacity_slider.setStyleSheet(ADJUST_STYLE)
        
        # 添加透明度数值显示标签
        self.opacity_value = QLabel("80%")
        self.opacity_value.setStyleSheet("color: white; min-width: 40px;")
        
        # 连接滑块值变化信号到更新标签函数
        self.opacity_slider.valueChanged.connect(self.update_opacity_value)

        # 控制按钮
        self.pin_button = QPushButton("📌")
        self.pin_button.setCheckable(True)
        self.pin_button.setObjectName("pinButton")  # 添加对象名
        self.min_button = QPushButton("－")
        self.close_button = QPushButton("×")

        # 在 CustomTitleBar 类的 __init__ 方法中，在控制按钮之前添加：
        # 添加二次认证码显示区域
        # self.mfa_label = QLabel("")
        # self.mfa_label.setStyleSheet("""
        #     QLabel {
        #         color: #00ff00;
        #         background: rgba(0, 0, 0, 100);
        #         border-radius: 5px;
        #         padding: 2px 8px;
        #         font-family: monospace;
        #         font-size: 14px;
        #     }
        # """)

        layout.addWidget(self.title)
        layout.addStretch()
        layout.addWidget(self.opacity_slider)  # 添加透明度滑块
        layout.addWidget(self.opacity_value)   # 添加透明度数值显示
        # layout.addWidget(self.mfa_label)
        layout.addWidget(self.pin_button)
        layout.addWidget(self.min_button)
        layout.addWidget(self.close_button)

        self.opacity_slider.valueChanged.connect(self.parent().setOpacity)
        self.min_button.clicked.connect(self.parent().showMinimized)
        self.close_button.clicked.connect(self.parent().close)
        self.pin_button.clicked.connect(self.parent().toggle_window_top)  # 连接置顶功能
    
    def update_opacity_value(self, value):
        """更新透明度数值显示"""
        self.opacity_value.setText(f"{value}%")
