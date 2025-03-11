from PyQt6.QtWidgets import (
    QWidget, QHBoxLayout, QPushButton, QLabel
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
        # layout.addWidget(self.mfa_label)
        layout.addWidget(self.pin_button)
        layout.addWidget(self.min_button)
        layout.addWidget(self.close_button)

        self.min_button.clicked.connect(self.parent().showMinimized)
        self.close_button.clicked.connect(self.parent().close)
        self.pin_button.clicked.connect(self.parent().toggle_window_top)  # 连接置顶功能
