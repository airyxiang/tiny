from PyQt6.QtCore import Qt, QRectF
from PyQt6.QtGui import QBrush, QColor, QCursor, QGuiApplication, QPainter, QPen
from PyQt6.QtWidgets import QApplication, QHBoxLayout, QLabel, QWidget


_VALID_CORNERS = {"top-left", "top-right", "bottom-left", "bottom-right"}


class SensitiveIndicator(QWidget):
    def __init__(self, parent=None):
        super().__init__(parent)
        self.setWindowFlags(
            Qt.WindowType.FramelessWindowHint
            | Qt.WindowType.WindowStaysOnTopHint
            | Qt.WindowType.Tool
            | Qt.WindowType.NoDropShadowWindowHint
        )
        self.setAttribute(Qt.WidgetAttribute.WA_TranslucentBackground)
        self.setAttribute(Qt.WidgetAttribute.WA_ShowWithoutActivating)
        self.setFocusPolicy(Qt.FocusPolicy.NoFocus)
        self.setCursor(Qt.CursorShape.PointingHandCursor)

        self._corner = "bottom-right"
        self._margin = 16

        layout = QHBoxLayout(self)
        layout.setContentsMargins(12, 6, 12, 6)
        layout.setSpacing(6)

        dot = QLabel("●")
        dot.setStyleSheet("color: #FF453A; font-size: 12px;")
        label = QLabel("敏感（点击清空）")
        label.setStyleSheet("color: white; font-size: 12px;")
        layout.addWidget(dot)
        layout.addWidget(label)

    def paintEvent(self, event):
        painter = QPainter(self)
        painter.setRenderHint(QPainter.RenderHint.Antialiasing, True)
        rect = QRectF(self.rect()).adjusted(0.5, 0.5, -0.5, -0.5)
        painter.setBrush(QBrush(QColor(28, 28, 30, 235)))
        painter.setPen(QPen(QColor(255, 69, 58, 140), 1))
        painter.drawRoundedRect(rect, 10.0, 10.0)

    def mousePressEvent(self, event):
        if event.button() == Qt.MouseButton.LeftButton:
            QApplication.clipboard().clear()
            self.hide()
        super().mousePressEvent(event)

    def show_at_corner(self, corner: str) -> None:
        self._corner = corner if corner in _VALID_CORNERS else "bottom-right"
        self.adjustSize()
        self._reposition()
        if self.isVisible():
            self.raise_()
        else:
            self.show()
            self.raise_()

    def _reposition(self) -> None:
        screen = QGuiApplication.screenAt(QCursor.pos()) or QGuiApplication.primaryScreen()
        if screen is None:
            return
        geom = screen.availableGeometry()
        w, h = self.width(), self.height()
        m = self._margin
        if self._corner == "top-left":
            x, y = geom.left() + m, geom.top() + m
        elif self._corner == "top-right":
            x, y = geom.right() - w - m, geom.top() + m
        elif self._corner == "bottom-left":
            x, y = geom.left() + m, geom.bottom() - h - m
        else:
            x, y = geom.right() - w - m, geom.bottom() - h - m
        self.move(x, y)
