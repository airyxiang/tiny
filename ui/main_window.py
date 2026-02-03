import base64
import logging
import os
import sys
from datetime import datetime
from urllib.parse import urlparse

from PyQt6.QtCore import Qt, QSize, QEvent, QFileInfo, QMimeData, QTimer, QUrl
from PyQt6.QtGui import QColor, QBrush, QPixmap, QIcon, QKeySequence, QShortcut
from PyQt6.QtWidgets import QMainWindow, QWidget, QVBoxLayout, QApplication, QLineEdit, QHBoxLayout, QLabel, \
    QScrollArea, QGridLayout, QFrame, QListWidgetItem, QInputDialog, QPushButton, QFormLayout, QDialog, \
    QDialogButtonBox, QFileIconProvider, QListView, QMessageBox, QSpinBox, QCheckBox, QToolButton

from pynput.keyboard import Controller, Key

from .calculator import CalculatorWidget
from .favorites_list import FavoritesList
from .list_widgets import (
    ClipboardItemDelegate,
    DraggableListWidget,
    ROLE_BADGE,
    ROLE_PINNED,
    ROLE_SUBTITLE,
    ROLE_VIEW_MODE,
)
from .styles import TITLE_BAR_STYLE, SEARCH_STYLE, PAST_STYLE, SCROLL_STYLE, MFA_STYLE, BACKGROUND_STYLE, \
    BACKGROUND_FRAME_STYLE, CALCULATOR_STYLE, CODE_DISPLAY, FAVORITES_STYLE, DIALOG_STYLE
from .title import CustomTitleBar

logger = logging.getLogger(__name__)


def _format_file_size(num_bytes: int | None) -> str:
    if num_bytes is None:
        return "Unknown"
    if num_bytes < 1024:
        return f"{num_bytes} B"
    if num_bytes < 1024**2:
        return f"{num_bytes / 1024:.1f} KB"
    if num_bytes < 1024**3:
        return f"{num_bytes / (1024**2):.1f} MB"
    return f"{num_bytes / (1024**3):.1f} GB"


def _relative_time(ts: datetime) -> str:
    delta = datetime.now() - ts
    seconds = int(delta.total_seconds())
    if seconds < 0:
        seconds = 0
    if seconds < 60:
        return f"{seconds}s ago"
    minutes = seconds // 60
    if minutes < 60:
        return f"{minutes}m ago"
    hours = minutes // 60
    if hours < 24:
        return f"{hours}h ago"
    days = hours // 24
    return f"{days}d ago"


def _extract_local_paths(text: str) -> list[str]:
    paths: list[str] = []
    for raw in text.splitlines():
        candidate = raw.strip().replace("\x00", "")
        if not candidate:
            continue

        if candidate.startswith("file:"):
            url = QUrl(candidate)
            if url.isLocalFile():
                local_path = url.toLocalFile()
                if local_path:
                    paths.append(local_path)
            continue

        expanded = os.path.expanduser(candidate)
        if os.path.isabs(expanded):
            paths.append(expanded)
    return paths


def _first_non_empty_line(text: str) -> str:
    for line in text.splitlines():
        candidate = line.strip()
        if candidate:
            return candidate
    return ""


def _truncate_preview(text: str, max_chars: int = 220) -> str:
    clean = text.strip()
    if len(clean) <= max_chars:
        return clean
    return clean[: max_chars - 1].rstrip() + "…"


def _truncate_multiline_preview(
    text: str,
    *,
    max_chars: int = 220,
    max_lines: int = 4,
) -> str:
    clean = text.strip()
    if not clean:
        return ""

    lines: list[str] = []
    for line in clean.splitlines():
        candidate = line.rstrip()
        if not candidate.strip():
            continue
        lines.append(candidate)
        if len(lines) >= max_lines:
            break

    if not lines:
        lines = [clean]
    return _truncate_preview("\n".join(lines), max_chars=max_chars)


class ClipboardGUI(QMainWindow):
    def __init__(self, clipboard_manager):
        super().__init__()
        self.clipboard_manager = clipboard_manager
        self.clipboard_manager.content_changed.connect(self._on_clipboard_item_changed)
        self._clipboard_view_mode = "cards"
        self.init_ui()
        self.old_pos = None
        self.is_top = False  # 初始化为非置顶状态
        self.global_hotkey = None

        # 修改窗口标志，添加可调整大小的标志
        self.setWindowFlags(
            Qt.WindowType.FramelessWindowHint |
            Qt.WindowType.WindowMaximizeButtonHint |
            Qt.WindowType.WindowMinimizeButtonHint
        )

        # 设置窗口属性，允许在失去焦点时继续运行
        self.setAttribute(Qt.WidgetAttribute.WA_QuitOnClose, False)
        self.setAttribute(Qt.WidgetAttribute.WA_MacAlwaysShowToolWindow, True)

        # 移除这行，因为已经在main.py中设置了全局监听
        # QApplication.instance().clipboard().dataChanged.connect(self.clipboard_manager._on_clipboard_change)
        self.refresh_views()

        self.setWindowFlags(Qt.WindowType.FramelessWindowHint | Qt.WindowType.WindowMaximizeButtonHint)
        if sys.platform == "darwin":
            self.setWindowFlag(Qt.WindowType.Tool, True)

        # 添加本地快捷键 Command+W 响应最小化
        # self.shortcut_minimize = QShortcut(QKeySequence(MIN), self)
        # self.shortcut_minimize.activated.connect(self.hideToBackground)

        self.shortcut_search = QShortcut(QKeySequence("Ctrl+F"), self)
        self.shortcut_search.activated.connect(self.focus_search)

    def focus_search(self):
        """将焦点设置到搜索框"""
        self.search_input.setFocus()
        self.search_input.selectAll()

    def _on_view_toggle(self, checked: bool) -> None:
        self._clipboard_view_mode = "list" if checked else "cards"
        self._apply_clipboard_view_mode()
        self.refresh_views()

    def _apply_clipboard_view_mode(self) -> None:
        if not hasattr(self, "list_widget"):
            return

        if self._clipboard_view_mode == "list":
            self.list_widget.setViewMode(QListView.ViewMode.ListMode)
            self.list_widget.setUniformItemSizes(False)
            self.list_widget.setFlow(self.list_widget.Flow.TopToBottom)
            self.list_widget.setWrapping(False)
            self.list_widget.set_auto_column_counts(None)
            self.list_widget.set_column_count(1)
            self.list_widget.set_layout_padding(14)
            self.list_widget.setSpacing(6)

            icon = QIcon.fromTheme("view-list")
            self.view_toggle_button.setIcon(icon if not icon.isNull() else QIcon())
            self.view_toggle_button.setText("列表")
        else:
            self.list_widget.setViewMode(QListView.ViewMode.IconMode)
            self.list_widget.setUniformItemSizes(True)
            self.list_widget.setFlow(self.list_widget.Flow.LeftToRight)
            self.list_widget.setWrapping(True)
            self.list_widget.set_auto_column_counts(None)
            self.list_widget.set_column_count(3)
            self.list_widget.set_layout_padding(24)
            self.list_widget.setSpacing(10)

            icon = QIcon.fromTheme("view-grid")
            self.view_toggle_button.setIcon(icon if not icon.isNull() else QIcon())
            self.view_toggle_button.setText("卡片")

    def showEvent(self, event):
        """窗口显示时触发"""
        super().showEvent(event)
        self.title_bar.refresh_public_ip_if_stale()
        self.focus_search()

    def focusInEvent(self, event):
        """窗口获得焦点时触发"""
        super().focusInEvent(event)
        self.focus_search()

    def hideToBackground(self):
        """隐藏窗口但保持程序运行"""
        self.hide()

    def show_and_activate(self):
        """显示并激活窗口"""
        self.show()
        self.setWindowState(self.windowState() & ~Qt.WindowState.WindowMinimized | Qt.WindowState.WindowActive)
        self.raise_()
        self.activateWindow()
        self.focus_search()

    def toggle_visibility(self):
        if self.isVisible():
            self.hideToBackground()
        else:
            self.show_and_activate()

    def unregister_global_hotkey(self) -> None:
        if self.global_hotkey is None:
            return
        self.global_hotkey.unregister()

    def toggle_window_top(self):
        self.is_top = not self.is_top
        self.setWindowFlag(Qt.WindowType.WindowStaysOnTopHint, self.is_top)
        self.setAttribute(Qt.WidgetAttribute.WA_AlwaysStackOnTop, self.is_top)
        self.title_bar.pin_button.setChecked(self.is_top)
        self.title_bar.pin_button.setStyleSheet(TITLE_BAR_STYLE)
        self.show()
        self.raise_()

    def _get_item_base_color(self, content_type: str) -> QColor:
        color_alpha = 210
        palette = {
            "text": QColor("#E8F0FE"),
            "image": QColor("#E6F4EA"),
            "url": QColor("#F3E8FD"),
            "file-promise": QColor("#FEF3E2"),
            "binary": QColor("#ECEFF1"),
        }
        color = palette.get(content_type, QColor("#ECEFF1"))
        color.setAlpha(color_alpha)
        return color

    def _blend_colors(self, base: QColor, overlay: QColor, ratio: float) -> QColor:
        clamped_ratio = max(0.0, min(1.0, ratio))
        inv_ratio = 1.0 - clamped_ratio
        blended = QColor(
            int(base.red() * inv_ratio + overlay.red() * clamped_ratio),
            int(base.green() * inv_ratio + overlay.green() * clamped_ratio),
            int(base.blue() * inv_ratio + overlay.blue() * clamped_ratio),
        )
        blended.setAlpha(base.alpha())
        return blended

    def _get_item_background_brush(self, item) -> QBrush:
        color = self._get_item_base_color(item.content_type)
        if item.pinned:
            pinned_tint = QColor("#FFF2CC")
            pinned_tint.setAlpha(color.alpha())
            color = self._blend_colors(color, pinned_tint, 0.25)
        return QBrush(color)

    def _on_filter_all_toggled(self, checked: bool) -> None:
        if not checked:
            if not any(cb.isChecked() for cb in self._type_filter_checkboxes):
                blocker = QSignalBlocker(self.filter_all_checkbox)
                self.filter_all_checkbox.setChecked(True)
                del blocker
            return

        for checkbox in self._type_filter_checkboxes:
            blocker = QSignalBlocker(checkbox)
            checkbox.setChecked(False)
            del blocker
        self.refresh_views()

    def _on_filter_specific_toggled(self, _checked: bool) -> None:
        if any(cb.isChecked() for cb in self._type_filter_checkboxes):
            blocker = QSignalBlocker(self.filter_all_checkbox)
            self.filter_all_checkbox.setChecked(False)
            del blocker
        else:
            blocker = QSignalBlocker(self.filter_all_checkbox)
            self.filter_all_checkbox.setChecked(True)
            del blocker

        self.refresh_views()

    def _filter_clipboard_items_by_type(self, items):
        if self.filter_all_checkbox.isChecked():
            return items

        allowed_types = set()
        if self.filter_image_checkbox.isChecked():
            allowed_types.add("image")
        if self.filter_text_checkbox.isChecked():
            allowed_types.add("text")
        if self.filter_object_checkbox.isChecked():
            allowed_types.update({"file-promise", "binary"})
        if self.filter_link_checkbox.isChecked():
            allowed_types.add("url")

        return [item for item in items if item.content_type in allowed_types]

    def open_settings(self) -> None:
        dialog = QDialog(self)
        dialog.setWindowTitle("设置")
        dialog.setMinimumWidth(360)
        dialog.setStyleSheet(DIALOG_STYLE)

        layout = QFormLayout(dialog)

        hotkey_input = QLineEdit()
        hotkey_input.setPlaceholderText("例如：ctrl+alt+cmd+i")

        stored_hotkey = self.clipboard_manager.db.get_setting("show_hotkey")
        if stored_hotkey:
            hotkey_input.setText(stored_hotkey)
        else:
            from configuration.hotkey import SHOW
            hotkey_input.setText(SHOW)

        max_items_input = QSpinBox()
        max_items_input.setRange(10, 1000)
        max_items_input.setValue(self.clipboard_manager.max_items)

        stored_max_items = self.clipboard_manager.db.get_setting("max_items")
        if stored_max_items:
            max_items_input.setValue(int(stored_max_items))

        layout.addRow("唤起快捷键:", hotkey_input)
        layout.addRow("最大记录数:", max_items_input)

        button_box = QDialogButtonBox(
            QDialogButtonBox.StandardButton.Ok
            | QDialogButtonBox.StandardButton.Cancel
        )
        button_box.accepted.connect(dialog.accept)
        button_box.rejected.connect(dialog.reject)
        layout.addRow(button_box)

        def validate_and_accept() -> None:
            if not hotkey_input.text().strip():
                QMessageBox.warning(self, "错误", "快捷键不能为空")
                return
            dialog.accept()

        button_box.accepted.disconnect()
        button_box.accepted.connect(validate_and_accept)

        if dialog.exec() != QDialog.DialogCode.Accepted:
            return

        new_hotkey = hotkey_input.text().strip()
        new_max_items = max_items_input.value()

        max_items_saved = False
        if stored_max_items is None or new_max_items != int(stored_max_items):
            self.clipboard_manager.max_items = new_max_items
            self.clipboard_manager.db.set_setting("max_items", str(new_max_items))
            max_items_saved = True

        if stored_hotkey is None:
            from configuration.hotkey import SHOW
            stored_hotkey = SHOW

        hotkey_saved = False
        hotkey_failed = False
        if new_hotkey != stored_hotkey:
            hotkey_updated = self._apply_global_hotkey(new_hotkey)
            if hotkey_updated:
                self.clipboard_manager.db.set_setting("show_hotkey", new_hotkey)
                hotkey_saved = True
            else:
                hotkey_failed = True

        if not max_items_saved and not hotkey_saved:
            return

        if hotkey_failed:
            QMessageBox.information(
                self,
                "成功",
                "最大记录数已保存；快捷键注册失败，已保持原快捷键",
            )
            return

        QMessageBox.information(self, "成功", "设置已保存")

    def _apply_global_hotkey(self, shortcut: str) -> bool:
        if self.global_hotkey is None:
            QMessageBox.warning(self, "错误", "快捷键尚未初始化")
            return False

        old_hotkey = self.global_hotkey
        old_hotkey.unregister()

        from core.hotkey import GlobalHotkey

        new_hotkey = GlobalHotkey(shortcut, self)
        new_hotkey.triggered.connect(self.toggle_visibility)
        result = new_hotkey.register()
        if result.success:
            self.global_hotkey = new_hotkey
            return True

        old_result = old_hotkey.register()
        if not old_result.success:
            logger.error(
                "Failed to re-register old global hotkey: %s",
                old_result.error,
            )
        self.global_hotkey = old_hotkey

        normalized = result.normalized_shortcut or "<unknown>"
        QMessageBox.warning(
            self,
            "Hotkey registration failed",
            "Global hotkey could not be registered.\n\n"
            f"Shortcut: {shortcut}\n"
            f"Normalized: {normalized}\n"
            f"Error: {result.error}\n\n"
            "On macOS, grant permissions in:\n"
            "System Settings → Privacy & Security → Accessibility\n"
            "and possibly Input Monitoring.",
        )
        return False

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
        self.background = QFrame()
        self.background.setObjectName("background")
        bg_layout = QVBoxLayout(self.background)
        bg_layout.setContentsMargins(10, 10, 10, 10)

        # 添加自定义标题栏
        self.title_bar = CustomTitleBar(self)
        bg_layout.addWidget(self.title_bar)

        # 搜索框
        self.search_input = QLineEdit()
        self.search_input.setPlaceholderText('搜索内容或标签...')
        self.search_input.textChanged.connect(self.search_items)
        self.search_input.setStyleSheet(SEARCH_STYLE)
        # 添加键盘事件过滤器
        self.search_input.installEventFilter(self)
        # bg_layout.addWidget(self.search_input)

        # 中间区域容器
        middle_container = QWidget()
        middle_layout = QHBoxLayout(middle_container)

        # 左侧剪贴板列表
        clipboard_container = QWidget()
        clipboard_layout = QVBoxLayout(clipboard_container)
        clipboard_layout.setContentsMargins(0, 0, 0, 0)
        clipboard_layout.setSpacing(10)

        filter_container = QWidget()
        filter_layout = QHBoxLayout(filter_container)
        filter_layout.setContentsMargins(10, 6, 10, 6)
        filter_layout.setSpacing(30)

        self.filter_all_checkbox = QCheckBox("全部")
        self.filter_image_checkbox = QCheckBox("图片")
        self.filter_text_checkbox = QCheckBox("文本")
        self.filter_object_checkbox = QCheckBox("对象")
        self.filter_link_checkbox = QCheckBox("链接")

        self.filter_all_checkbox.setChecked(True)
        self._type_filter_checkboxes = [
            self.filter_image_checkbox,
            self.filter_text_checkbox,
            self.filter_object_checkbox,
            self.filter_link_checkbox,
        ]

        for checkbox in [self.filter_all_checkbox] + self._type_filter_checkboxes:
            checkbox.setStyleSheet(
                "QCheckBox { color: white; padding: 0px 6px; }"
                "QCheckBox::indicator { width: 12px; height: 12px; }"
            )
            checkbox.setFixedWidth(64)
            filter_layout.addWidget(checkbox)
        filter_layout.addStretch()

        self.view_toggle_button = QToolButton()
        self.view_toggle_button.setCheckable(True)
        self.view_toggle_button.setToolTip("切换视图")
        self.view_toggle_button.setToolButtonStyle(
            Qt.ToolButtonStyle.ToolButtonTextBesideIcon
        )
        self.view_toggle_button.setStyleSheet(
            "QToolButton { color: white; padding: 0px 8px; }"
            "QToolButton:checked { background: rgba(255, 255, 255, 0.15); }"
        )
        self.view_toggle_button.toggled.connect(self._on_view_toggle)
        filter_layout.addWidget(self.view_toggle_button)

        self.filter_all_checkbox.toggled.connect(self._on_filter_all_toggled)
        for checkbox in self._type_filter_checkboxes:
            checkbox.toggled.connect(self._on_filter_specific_toggled)

        clipboard_layout.addWidget(filter_container)

        self.list_widget = DraggableListWidget()
        self.list_widget.setStyleSheet(PAST_STYLE)
        self.list_widget.setIconSize(QSize(48, 48))
        self.list_widget.setItemDelegate(ClipboardItemDelegate(self.list_widget))
        self.list_widget.currentItemChanged.connect(self._on_clipboard_current_item_changed)
        self.list_widget.itemDoubleClicked.connect(self.copy_from_clipboard_items)
        self.list_widget.installEventFilter(self)  # 为列表控件添加事件过滤器
        self.view_toggle_button.blockSignals(True)
        self.view_toggle_button.setChecked(self._clipboard_view_mode == "list")
        self.view_toggle_button.blockSignals(False)
        self._apply_clipboard_view_mode()
        clipboard_layout.addWidget(self.list_widget)

        # 右侧区域
        right_container = QWidget()
        right_layout = QVBoxLayout(right_container)

        right_layout.addWidget(self.search_input)

        # MFA 区域
        mfa_label = QLabel("MFA")
        mfa_label.setStyleSheet("color: white;")

        mfa_header_layout = QHBoxLayout()
        mfa_header_layout.setContentsMargins(0, 0, 0, 0)
        mfa_header_layout.addWidget(mfa_label)

        self.add_mfa_button = QPushButton("+")
        self.add_mfa_button.setStyleSheet("""
                    QPushButton {
                        color: white;
                        background: transparent;
                        border-radius: 3px;
                        padding: 0px 3px;
                    }
                    QPushButton:hover {
                        background: rgba(255, 255, 255, 0.1);
                    }
                """)
        self.add_mfa_button.setFixedSize(20, 20)
        self.add_mfa_button.clicked.connect(self.add_mfa_code)
        mfa_header_layout.addStretch()
        mfa_header_layout.addWidget(self.add_mfa_button)

        right_layout.addLayout(mfa_header_layout)

        # 创建滚动区域
        scroll_area = QScrollArea()
        scroll_area.setObjectName("mfa_scroll_area")
        scroll_area.setWidgetResizable(True)
        scroll_area.setFrameShape(QFrame.Shape.NoFrame)
        scroll_area.setStyleSheet(SCROLL_STYLE + MFA_STYLE)

        # 修改 MFA 显示区域
        mfa_container = QWidget()
        mfa_layout = QGridLayout(mfa_container)
        mfa_layout.setSpacing(10)

        self.mfa_displays = {}
        self.mfa_list = QWidget()
        self.mfa_list.setStyleSheet("background: transparent; border: none;")
        mfa_list_layout = QGridLayout()
        mfa_list_layout.setContentsMargins(8, 8, 8, 8)
        mfa_list_layout.setSpacing(10)
        self.mfa_list.setLayout(mfa_list_layout)

        scroll_area.setWidget(self.mfa_list)
        right_layout.addWidget(scroll_area)

        # 收藏区域
        favorites_label = QLabel("Favorites")
        favorites_label.setStyleSheet("color: white;")
        right_layout.addWidget(favorites_label)

        self.favorites_list = FavoritesList(self.clipboard_manager, self)
        self.favorites_list.setStyleSheet(FAVORITES_STYLE)  # 使用新的样式
        self.favorites_list.itemClicked.connect(self.show_favorite_content)
        self.favorites_list.itemDoubleClicked.connect(self.copy_from_favorite)
        right_layout.addWidget(self.favorites_list)

        # 添加到中间布局
        middle_layout.addWidget(clipboard_container, 7)
        middle_layout.addWidget(right_container, 3)

        bg_layout.addWidget(middle_container)
        # 设置整体样式
        self.setStyleSheet(BACKGROUND_STYLE)

        # 设置背景框架的样式
        self.background.setStyleSheet(BACKGROUND_FRAME_STYLE)

        # 底部计算器区域
        self.calculator = CalculatorWidget()
        self.calculator.setStyleSheet(CALCULATOR_STYLE)
        bg_layout.addWidget(self.calculator)

        main_layout.addWidget(self.background)

        # 设置窗口大小和位置
        self.resize(1200, 800)
        screen = self.screen().geometry()
        x = (screen.width() - self.width()) // 2
        y = (screen.height() - self.height()) // 2
        self.move(x, y)
        self.update_favorites()

    def copy_item_to_clipboard(self, item, clipboard_items):
        item_id = item.data(Qt.ItemDataRole.UserRole)
        clipboard = QApplication.clipboard()

        # 获取并复制内容
        for clipboard_item in clipboard_items:
            if clipboard_item.id == item_id:
                previously_blocked = clipboard.signalsBlocked()
                clipboard.blockSignals(True)
                try:
                    if clipboard_item.content_type == "text":
                        clipboard.setText(clipboard_item.content)
                    elif clipboard_item.content_type == "image":
                        try:
                            img_data = base64.b64decode(clipboard_item.content)
                            pixmap = QPixmap()
                            pixmap.loadFromData(img_data)
                            clipboard.setPixmap(pixmap)
                        except Exception:
                            logger.exception("Failed to copy image to clipboard")
                    elif clipboard_item.content_type in {"url", "file-promise"}:
                        paths: list[str] = []
                        for raw in clipboard_item.content.splitlines():
                            candidate = raw.strip().replace("\x00", "")
                            if not candidate:
                                continue

                            if candidate.startswith("file:"):
                                url = QUrl(candidate)
                                if url.isLocalFile():
                                    local_path = url.toLocalFile()
                                    if local_path:
                                        paths.append(local_path)
                                continue

                            expanded = os.path.expanduser(candidate)
                            if os.path.isabs(expanded):
                                paths.append(expanded)

                        if paths:
                            mime_data = QMimeData()
                            mime_data.setUrls(
                                [QUrl.fromLocalFile(path) for path in paths]
                            )
                            clipboard.setMimeData(mime_data)
                        else:
                            clipboard.setText(clipboard_item.content)
                    elif clipboard_item.content_type == "binary":
                        QMessageBox.warning(self, "错误", "无法复制二进制数据")
                finally:
                    clipboard.blockSignals(previously_blocked)
                return clipboard_item
        return None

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
        value = opacity / 100.0
        self.setWindowOpacity(value)

    def update_list(self, items=None):
        self.list_widget.clear()
        clipboard_items = items if items is not None else self.clipboard_manager.items
        icon_provider = QFileIconProvider()
        preview_max_chars = 300 if self._clipboard_view_mode == "cards" else 900
        preview_max_lines = 4 if self._clipboard_view_mode == "cards" else 3
        for item in clipboard_items:
            list_item = QListWidgetItem()
            title = ""
            subtitle = ""
            badge = item.content_type.upper()
            icon = QIcon()

            if item.content_type == "text":
                content = item.content or ""
                subtitle = _truncate_multiline_preview(
                    content,
                    max_chars=preview_max_chars,
                    max_lines=preview_max_lines,
                )
                badge = "TEXT"
                icon = QIcon.fromTheme("text-plain")
            elif item.content_type == "image":
                badge = "IMG"
                try:
                    img_data = base64.b64decode(item.content)
                    pixmap = QPixmap()
                    pixmap.loadFromData(img_data)
                    if not pixmap.isNull():
                        icon_pixmap = pixmap.scaled(
                            QSize(48, 48),
                            Qt.AspectRatioMode.KeepAspectRatio,
                            Qt.TransformationMode.SmoothTransformation,
                        )
                        icon = QIcon(icon_pixmap)
                    if icon.isNull():
                        icon = QIcon.fromTheme("image-x-generic")
                except Exception:
                    logger.exception("Failed to render image list item")
                    icon = QIcon.fromTheme("image-x-generic")
                subtitle = "Image"
            elif item.content_type == "url":
                badge = "URL"
                icon = QIcon.fromTheme("text-html")
                content = (item.content or "").strip()
                paths = _extract_local_paths(content)
                if paths:
                    subtitle = _truncate_multiline_preview(
                        "\n".join(paths),
                        max_chars=preview_max_chars,
                        max_lines=preview_max_lines,
                    )
                    icon = icon_provider.icon(QFileInfo(paths[0]))
                else:
                    subtitle = _truncate_multiline_preview(
                        content,
                        max_chars=preview_max_chars,
                        max_lines=preview_max_lines,
                    )
            elif item.content_type == "file-promise":
                badge = "FILE"
                content = (item.content or "").strip()
                paths = _extract_local_paths(content)
                if paths:
                    icon = icon_provider.icon(QFileInfo(paths[0]))
                    subtitle = _truncate_multiline_preview(
                        "\n".join(paths),
                        max_chars=preview_max_chars,
                        max_lines=preview_max_lines,
                    )
                else:
                    icon = QIcon.fromTheme("text-x-generic")
                    subtitle = _truncate_multiline_preview(
                        content,
                        max_chars=preview_max_chars,
                        max_lines=preview_max_lines,
                    )
            elif item.content_type == "binary":
                badge = "BIN"
                icon = QIcon.fromTheme("application-octet-stream")
                subtitle = "Binary data"
            else:
                icon = QIcon.fromTheme("text-x-generic")
                subtitle = _truncate_multiline_preview(
                    item.content or f"[{item.content_type}]",
                    max_chars=preview_max_chars,
                    max_lines=preview_max_lines,
                )

            list_item.setBackground(self._get_item_background_brush(item))
            list_item.setText("")
            if not icon.isNull():
                list_item.setIcon(icon)

            list_item.setData(ROLE_SUBTITLE, subtitle)
            list_item.setData(ROLE_BADGE, badge)
            list_item.setData(ROLE_PINNED, 1 if item.pinned else 0)
            list_item.setData(ROLE_VIEW_MODE, self._clipboard_view_mode)
            base_width = 320 if self._clipboard_view_mode == "list" else 260
            list_item.setSizeHint(QSize(base_width, 96))

            list_item.setData(Qt.ItemDataRole.UserRole, item.id)
            self.list_widget.addItem(list_item)

    def search_items(self):
        self.refresh_views()

    def pin_item(self, item_id):
        self.clipboard_manager.pin_item(item_id)
        self.update_list()

    def closeEvent(self, event):
        # 关闭窗口时最小化到系统托盘而不是退出
        event.ignore()
        self.hide()

    def hideEvent(self, event):
        # 不需要再次调用ignore和hide，这可能导致问题
        super().hideEvent(event)
        self.title_bar.mark_public_ip_stale()
        # 确保窗口隐藏时继续监听剪贴板
        # self.clipboard_manager._on_clipboard_change()

    def _on_clipboard_current_item_changed(self, current, _previous):
        if current is None:
            return
        self.show_item_content(current)

    def show_item_content(self, item):
        """显示选中项的内容"""
        item_id = item.data(Qt.ItemDataRole.UserRole)
        for clipboard_item in self.clipboard_manager.items:
            if clipboard_item.id == item_id:
                self.calculator.update_from_clipboard(clipboard_item.content, clipboard_item.content_type)
                break

    def update_mfa_codes(self):
        """更新 MFA 验证码显示"""
        from core.mfa import MFAService
        codes = MFAService.get_all_codes()

        layout = self.mfa_list.layout()
        if layout is None:
            layout = QGridLayout()
            self.mfa_list.setLayout(layout)
        else:
            while layout.count():
                item = layout.takeAt(0)
                widget = item.widget()
                if widget is not None:
                    widget.setParent(None)
                    widget.deleteLater()
        self.mfa_displays.clear()

        # 添加新的 MFA 显示项
        for i, code in enumerate(codes):
            name_label = QLabel(code.name)
            name_label.setStyleSheet("color: white;")

            code_display = QLineEdit(code.code)
            code_display.setReadOnly(True)
            code_display.setStyleSheet(CODE_DISPLAY)
            code_display.setAlignment(Qt.AlignmentFlag.AlignCenter)
            code_display.mouseDoubleClickEvent = lambda _, text=code.code: QApplication.clipboard().setText(text)

            layout.addWidget(name_label, i, 0)
            layout.addWidget(code_display, i, 1)

            self.mfa_displays[code.name] = code_display
            self.mfa_displays[code.name + "_label"] = name_label

    def toggle_maximize(self):
        """切换窗口最大化状态"""
        if self.isMaximized():
            self.showNormal()
            self.title_bar.max_button.setText("+")
        else:
            self.showMaximized()
            # self.title_bar.max_button.setText("□")

    def resizeEvent(self, event):
        """处理窗口大小调整事件"""
        super().resizeEvent(event)
        # 更新背景框的大小
        self.background.setGeometry(0, 0, self.width(), self.height())

    def _on_clipboard_item_changed(self, item):
        # Clipboard changes can arrive while the app is running in background.
        # Updating UI is fine, but we must never show/raise windows (toast, etc.)
        # because that can steal focus from the user's current app.
        if self.isHidden() or not self.isVisible() or self.isMinimized():
            return

        self.refresh_views()
        try:
            self.calculator.update_from_clipboard(item.content, item.content_type)
        except Exception:
            logger.exception("Failed to update calculator from clipboard item")

    def update_favorites(self, items=None):
        self.favorites_list.clear()
        favorite_items = items if items is not None else self.clipboard_manager.favorite_items
        for item in favorite_items:
            if item.tags:
                favorite_item = QListWidgetItem()
                display_text = f" {item.tags} "  # 添加空格以增加内边距效果
                favorite_item.setText(display_text)
                favorite_item.setData(Qt.ItemDataRole.UserRole, item.id)
                self.favorites_list.addItem(favorite_item)

    def show_favorite_content(self, item: QListWidgetItem):
        """显示收藏项的内容"""
        item_id = item.data(Qt.ItemDataRole.UserRole)
        for favorite_item in self.clipboard_manager.favorite_items:
            if favorite_item.id == item_id:
                self.calculator.update_from_clipboard(favorite_item.content, favorite_item.content_type)
                break

    def show_copy_success_toast(self):
        """异步显示复制成功的提示"""
        from ui.toast import ToastNotification
        toast = ToastNotification("复制成功", self, 3000)
        toast.show_toast()

    def eventFilter(self, obj, event):
        """事件过滤器，处理搜索框和列表的键盘事件"""
        if obj == self.search_input and event.type() == QEvent.Type.KeyPress:
            if event.key() == Qt.Key.Key_Down:
                # 当按下向下键时，将焦点转移到列表区域
                self.list_widget.setFocus()
                # 如果列表中有项目，选中第一项
                if self.list_widget.count() > 0:
                    self.list_widget.setCurrentRow(0)
                return True
            if event.key() == Qt.Key.Key_Up:
                self.list_widget.setFocus()
                if self.list_widget.count() > 0:
                    self.list_widget.setCurrentRow(self.list_widget.count() - 1)
                return True
        if obj == self.list_widget and event.type() == QEvent.Type.KeyPress:
            if event.key() == Qt.Key.Key_Return or event.key() == Qt.Key.Key_Enter:
                # 当在列表中按下回车键时，复制并粘贴到唤起前的位置，然后隐藏窗口
                current_item = self.list_widget.currentItem()
                if current_item:
                    self.paste_from_clipboard_items(current_item)
                return True
        return super().eventFilter(obj, event)

    def copy_from_clipboard_items(self, item):
        clipboard_item = self.copy_item_to_clipboard(
            item,
            self.clipboard_manager.items,
        )
        if clipboard_item is None:
            return

        self.clipboard_manager.touch_item(clipboard_item.id)
        self.refresh_views()
        QTimer.singleShot(0, self.show_copy_success_toast)

    def paste_from_clipboard_items(self, item):
        clipboard_item = self.copy_item_to_clipboard(item, self.clipboard_manager.items)
        if clipboard_item is None:
            return

        self.hideToBackground()
        QTimer.singleShot(80, self._send_paste_keystroke)

    def copy_from_favorite(self, item):
        """处理收藏区域双击事件"""
        clipboard_item = self.copy_item_to_clipboard(
            item,
            self.clipboard_manager.favorite_items,
        )
        if clipboard_item is None:
            return
        QTimer.singleShot(0, self.show_copy_success_toast)

    def refresh_views(self):
        query = self.search_input.text().strip().lower()
        if not query:
            self.update_list(self._filter_clipboard_items_by_type(self.clipboard_manager.items))
            self.update_favorites()
            return

        filtered_clipboard = [
            item for item in self.clipboard_manager.items
            if self._match_item_query(item, query)
        ]
        filtered_clipboard = self._filter_clipboard_items_by_type(filtered_clipboard)
        filtered_favorites = [
            item for item in self.clipboard_manager.favorite_items
            if self._match_favorite_query(item, query)
        ]
        self.update_list(filtered_clipboard)
        self.update_favorites(filtered_favorites)

    def _match_item_query(self, item, query):
        if item.content_type in {"text", "url", "file-promise"}:
            if query in item.content.lower():
                return True
        if item.tags and query in str(item.tags).lower():
            return True
        return query in item.content_type.lower()

    def _match_favorite_query(self, item, query):
        if item.tags and query in str(item.tags).lower():
            return True
        if item.content_type in {"text", "url", "file-promise"}:
            return query in item.content.lower()
        return False

    def _send_paste_keystroke(self):
        try:
            controller = Controller()
            modifier = Key.cmd if sys.platform == "darwin" else Key.ctrl
            with controller.pressed(modifier):
                controller.press("v")
                controller.release("v")
        except Exception:
            logger.exception("Failed to send paste keystroke")

    def add_mfa_code(self):
        """Show dialog to add new MFA code"""
        dialog = QDialog(self)
        dialog.setWindowTitle("添加MFA")
        dialog.setMinimumWidth(300)
        dialog.setStyleSheet(DIALOG_STYLE)

        layout = QFormLayout(dialog)

        # Add input fields
        issuer_input = QLineEdit()
        issuer_input.setPlaceholderText("")
        name_input = QLineEdit()
        name_input.setPlaceholderText("名称")
        secret_input = QLineEdit()
        secret_input.setPlaceholderText("Secret")

        layout.setAlignment(Qt.AlignmentFlag.AlignLeft)
        layout.addRow("Issuer:", issuer_input)
        layout.addRow("Secret:", secret_input)
        layout.addRow("Name:", name_input)

        button_box = QDialogButtonBox(QDialogButtonBox.StandardButton.Ok | QDialogButtonBox.StandardButton.Cancel)
        button_box.accepted.connect(dialog.accept)
        button_box.rejected.connect(dialog.reject)
        layout.addRow(button_box)

        def validate_and_accept():
            if not issuer_input.text().strip() or not secret_input.text().strip():
                QMessageBox.warning(self, "错误", "请输入正确的值")
                return
            dialog.accept()

        button_box.accepted.disconnect()
        button_box.accepted.connect(validate_and_accept)

        if dialog.exec() == QDialog.DialogCode.Accepted:
            issuer = issuer_input.text().strip()
            secret = secret_input.text().strip()
            name = name_input.text().strip() if name_input.text().strip() else issuer

            try:
                self.clipboard_manager.add_mfa_code(name, secret, issuer)
                self.update_mfa_codes()  # Refresh the display
                QMessageBox.information(self, "Success", "MFA code added successfully")
            except Exception as exc:
                QMessageBox.critical(self, "Error", f"Failed to add MFA code: {exc}")
