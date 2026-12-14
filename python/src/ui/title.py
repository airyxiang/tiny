import json
import logging

from PyQt6.QtCore import Qt, QTimer, QUrl
from PyQt6.QtNetwork import QNetworkAccessManager, QNetworkReply, QNetworkRequest
from PyQt6.QtWidgets import (QHBoxLayout, QLabel, QPushButton, QSlider, QWidget)

from ui.styles import ADJUST_STYLE

logger = logging.getLogger(__name__)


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
        self.max_button.setEnabled(False)
        self.max_button.setToolTip("窗口大小和位置已锁定")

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
        self.pin_button.setToolTip("置顶显示（始终浮于其它窗口之上）")
        self.pin_button.setStyleSheet(
            """
            QPushButton#pinButton {
                color: rgba(255, 255, 255, 0.45);
                padding: 2px 8px;
                border-radius: 6px;
                background: rgba(255, 255, 255, 0.08);
            }
            QPushButton#pinButton:hover {
                background: rgba(255, 255, 255, 0.16);
            }
            QPushButton#pinButton:checked {
                color: white;
                background: rgba(10, 132, 255, 0.55);
            }
            """
        )

        # 设置按钮
        self.settings_button = QPushButton("⚙️")
        self.settings_button.setObjectName("settingsButton")

        self.minimal_mode_button = QPushButton("Minimalist")
        self.minimal_mode_button.setCheckable(True)
        self.minimal_mode_button.setObjectName("minimalModeButton")
        self.minimal_mode_button.setStyleSheet(
            """
            QPushButton {
                color: white;
                padding: 2px 8px;
                border-radius: 6px;
                background: rgba(255, 255, 255, 0.08);
            }
            QPushButton:checked {
                background: rgba(255, 255, 255, 0.20);
            }
            """
        )

        # 布局排列
        layout.addWidget(self.close_button)
        layout.addWidget(self.min_button)
        layout.addWidget(self.max_button)
        layout.addStretch()

        # Public IPv4 + country display (left of timestamp)
        self.public_ip_label = QLabel()
        self.public_ip_label.setStyleSheet("""
            color: white;
            min-width: 160px;
            padding: 2px 5px;
            border-radius: 3px;
        """)
        self.public_ip_label.setText("IP: Hidden")
        self.public_ip_label.setToolTip("点击后查询公网 IP")
        self.public_ip_label.setCursor(Qt.CursorShape.PointingHandCursor)
        self.public_ip_label.mousePressEvent = self.request_public_ip
        layout.addWidget(self.public_ip_label)

        # 添加时间戳显示标签（移动到透明度滑块左侧）
        self.timestamp_label = QLabel()
        self.timestamp_label.setStyleSheet("""
            color: white; 
            min-width: 80px;
            padding: 2px 5px;
            border-radius: 3px;
        """)
        self.timestamp_label.setCursor(Qt.CursorShape.PointingHandCursor)  # 添加鼠标指针样式
        self.timestamp_label.mousePressEvent = self.copy_timestamp  # 添加点击事件
        layout.addWidget(self.timestamp_label)

        layout.addWidget(self.opacity_slider)
        layout.addWidget(self.opacity_value)
        layout.addWidget(self.minimal_mode_button)
        layout.addWidget(self.settings_button)
        layout.addWidget(self.pin_button)

        # 信号连接
        self.opacity_slider.valueChanged.connect(self.update_opacity_value)
        self.opacity_slider.valueChanged.connect(self.parent().setOpacity)
        self.min_button.clicked.connect(self.parent().hideToBackground)
        self.close_button.clicked.connect(self.parent().hideToBackground)
        self.max_button.clicked.connect(self.parent().toggle_maximize)  # 添加最大化按钮事件
        self.pin_button.clicked.connect(self.parent().toggle_window_top)
        self.settings_button.clicked.connect(self.parent().open_settings)
        self.minimal_mode_button.clicked.connect(self.parent().toggle_minimal_mode)

        # 设置定时器更新时间戳
        self.timer = QTimer(self)
        self.timer.timeout.connect(self.update_timestamp)
        self.timer.start(1000)  # 每秒更新一次
        self.update_timestamp()  # 立即更新一次

        self._public_ip_is_stale = True
        self._public_ip_in_flight = False
        self._public_ip_request_id = 0
        self.network_manager = QNetworkAccessManager(self)

    def set_minimal_mode(self, enabled: bool) -> None:
        self.public_ip_label.setVisible(not enabled)
        self.timestamp_label.setVisible(not enabled)
        self.opacity_slider.setVisible(not enabled)
        self.opacity_value.setVisible(not enabled)
        self.settings_button.setVisible(not enabled)
        self.pin_button.setVisible(not enabled)
        self.minimal_mode_button.blockSignals(True)
        self.minimal_mode_button.setChecked(enabled)
        self.minimal_mode_button.blockSignals(False)
        self.minimal_mode_button.setText("Regular" if enabled else "Minimalist")

    def update_timestamp(self):
        """更新时间戳显示"""
        from time import time
        current_timestamp = int(time())
        self.timestamp_label.setText(str(current_timestamp))

    def copy_timestamp(self, event):
        """复制时间戳到剪贴板"""
        from PyQt6.QtWidgets import QApplication
        QApplication.clipboard().setText(self.timestamp_label.text())

        # 可选：添加视觉反馈
        original_style = self.timestamp_label.styleSheet()
        self.timestamp_label.setStyleSheet(original_style + "background-color: rgba(255, 255, 255, 0.2);")
        QTimer.singleShot(200, lambda: self.timestamp_label.setStyleSheet(original_style))

    def update_opacity_value(self, value):
        """更新透明度数值显示"""
        self.opacity_value.setText(f"{value}%")

    def mark_public_ip_stale(self) -> None:
        self._public_ip_is_stale = True

    def refresh_public_ip_if_stale(self) -> None:
        if not self._public_ip_is_stale:
            return
        self.refresh_public_ip()

    def request_public_ip(self, _event=None) -> None:
        self.refresh_public_ip()

    def refresh_public_ip(self) -> None:
        if self._public_ip_in_flight:
            return

        self._public_ip_in_flight = True
        self._public_ip_is_stale = False
        self._public_ip_request_id += 1
        request_id = self._public_ip_request_id

        self.public_ip_label.setText("IP: Loading...")

        request = QNetworkRequest(QUrl("https://api4.ipify.org?format=json"))
        reply = self.network_manager.get(request)
        reply.setProperty("request_id", request_id)
        reply.finished.connect(self._on_ipify_finished)

    def _on_ipify_finished(self) -> None:
        reply = self.sender()
        if not isinstance(reply, QNetworkReply):
            self.public_ip_label.setText("IP: Unavailable")
            self._public_ip_in_flight = False
            return

        request_id = reply.property("request_id")
        try:
            if request_id != self._public_ip_request_id:
                return

            if reply.error() != QNetworkReply.NetworkError.NoError:
                self.public_ip_label.setText("IP: Unavailable")
                self._public_ip_in_flight = False
                return

            payload = json.loads(bytes(reply.readAll()).decode("utf-8", errors="replace"))
            ip_address = payload.get("ip")
            if not ip_address:
                self.public_ip_label.setText("IP: Unavailable")
                self._public_ip_in_flight = False
                return

            request = QNetworkRequest(QUrl(f"https://ipwho.is/{ip_address}"))
            country_reply = self.network_manager.get(request)
            country_reply.setProperty("request_id", request_id)
            country_reply.setProperty("ip_address", ip_address)
            country_reply.finished.connect(self._on_ipwhois_finished)
        except Exception:
            logger.exception("Failed to fetch public IPv4")
            if request_id == self._public_ip_request_id:
                self.public_ip_label.setText("IP: Unavailable")
                self._public_ip_in_flight = False
        finally:
            reply.deleteLater()

    def _on_ipwhois_finished(self) -> None:
        reply = self.sender()
        if not isinstance(reply, QNetworkReply):
            self._public_ip_in_flight = False
            return

        request_id = reply.property("request_id")
        ip_address = reply.property("ip_address") or ""
        try:
            if request_id != self._public_ip_request_id:
                return

            if reply.error() != QNetworkReply.NetworkError.NoError:
                self.public_ip_label.setText(f"IP: {ip_address}")
                return

            payload = json.loads(bytes(reply.readAll()).decode("utf-8", errors="replace"))
            if payload.get("success") is False:
                self.public_ip_label.setText(f"IP: {ip_address}")
                return

            country = payload.get("country")
            if country:
                self.public_ip_label.setText(f"IP: {ip_address} ({country})")
            else:
                self.public_ip_label.setText(f"IP: {ip_address}")
        except Exception:
            logger.exception("Failed to fetch IP country")
            if request_id == self._public_ip_request_id:
                self.public_ip_label.setText(f"IP: {ip_address}")
        finally:
            if request_id == self._public_ip_request_id:
                self._public_ip_in_flight = False
            reply.deleteLater()
