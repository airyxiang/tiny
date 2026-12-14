import hashlib
import json
import logging
import os
import re
import subprocess
import tempfile
from typing import Callable, Optional

from PyQt6.QtCore import Qt, QSize, QEvent
from PyQt6.QtGui import QIcon, QPixmap, QImage
from PyQt6.QtWidgets import (
    QApplication,
    QFileIconProvider,
    QGridLayout,
    QHBoxLayout,
    QLabel,
    QLineEdit,
    QMessageBox,
    QPlainTextEdit,
    QPushButton,
    QScrollArea,
    QSizePolicy,
    QStyle,
    QToolButton,
    QVBoxLayout,
    QWidget,
)

from ui.editor import CodeEditor
from ui.language_tools import LanguageToolsWidget
from ui.styles import (
    CONVERSION_SECTION_STYLE,
    CONVERSION_STYLE,
    EDITOR_TOOLBAR_BUTTON_STYLE,
    INPUT_STYLE,
    SCROLL_STYLE,
)
from core.clipboard.image_payload import decode_image_payload_to_pixmap
from core.json_pretty import minify_json_tolerant, pretty_json_tolerant
from core.text_clean import normalize_whitespace

logger = logging.getLogger(__name__)

_BASE58_ALPHABET = "123456789ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz"
_BASE58_INDEX = {char: index for index, char in enumerate(_BASE58_ALPHABET)}
_HEX_RE = re.compile(r"^[0-9a-fA-F]+$")
_SUBETHAEDIT_APP_PATH = "/Applications/SubEthaEdit.app"


def _sha256(data: bytes) -> bytes:
    return hashlib.sha256(data).digest()


def _base58_encode(data: bytes) -> str:
    if not data:
        return ""

    value = int.from_bytes(data, byteorder="big")
    encoded = []
    while value > 0:
        value, remainder = divmod(value, 58)
        encoded.append(_BASE58_ALPHABET[remainder])

    leading_zeros = 0
    for byte in data:
        if byte != 0:
            break
        leading_zeros += 1

    return "1" * leading_zeros + "".join(reversed(encoded))


def _base58_decode(text: str) -> Optional[bytes]:
    if not text:
        return b""

    value = 0
    for char in text:
        digit = _BASE58_INDEX.get(char)
        if digit is None:
            return None
        value = value * 58 + digit

    decoded = value.to_bytes((value.bit_length() + 7) // 8, byteorder="big")
    leading_ones = 0
    for char in text:
        if char != "1":
            break
        leading_ones += 1
    return b"\x00" * leading_ones + decoded


def _base58check_encode(payload: bytes) -> str:
    checksum = _sha256(_sha256(payload))[:4]
    return _base58_encode(payload + checksum)


def _base58check_decode(text: str) -> Optional[bytes]:
    decoded = _base58_decode(text)
    if decoded is None or len(decoded) < 5:
        return None

    payload, checksum = decoded[:-4], decoded[-4:]
    expected = _sha256(_sha256(payload))[:4]
    if checksum != expected:
        return None
    return payload


def _strip_0x(value: str) -> str:
    if value.startswith(("0x", "0X")):
        return value[2:]
    return value


def _parse_hex_bytes(value: str, expected_length: int) -> Optional[bytes]:
    clean_value = _strip_0x(value.strip())
    if len(clean_value) != expected_length:
        return None
    if not _HEX_RE.fullmatch(clean_value):
        return None
    return bytes.fromhex(clean_value)


def _parse_evm_address(value: str) -> Optional[bytes]:
    return _parse_hex_bytes(value, 40)


def _parse_tron_hex(value: str) -> Optional[bytes]:
    payload = _parse_hex_bytes(value, 42)
    if payload is None:
        return None
    if payload[0] != 0x41:
        return None
    return payload


def _parse_tron_base58(value: str) -> Optional[bytes]:
    payload = _base58check_decode(value.strip())
    if payload is None:
        return None
    if len(payload) != 21 or payload[0] != 0x41:
        return None
    return payload


def _escape_control_characters(value: str) -> str:
    escaped = []
    for char in value:
        if char == "\n":
            escaped.append("\\n")
        elif char == "\r":
            escaped.append("\\r")
        elif char == "\t":
            escaped.append("\\t")
        else:
            code = ord(char)
            if code < 32 or code == 127:
                escaped.append(f"\\x{code:02X}")
            else:
                escaped.append(char)
    return "".join(escaped)


def _decode_ascii_codes(value: str) -> Optional[str]:
    clean_value = value.strip()
    if not clean_value:
        return None

    tokens = re.split(r"[\s,;]+", clean_value)
    codes = []
    for token in tokens:
        if not token:
            continue

        base = 10
        clean_token = token
        if clean_token.startswith(("0x", "0X")):
            base = 16
            clean_token = clean_token[2:]
        elif clean_token.startswith(("\\x", "\\X")):
            base = 16
            clean_token = clean_token[2:]

        if not clean_token:
            return None

        try:
            code = int(clean_token, base)
        except ValueError:
            return None

        if code < 0 or code > 127:
            return None
        codes.append(code)

    if not codes:
        return None
    return "".join(chr(code) for code in codes)


def _decode_unicode_escapes(value: str) -> Optional[str]:
    clean_value = value.strip()
    if not clean_value:
        return None

    if "\\u" in clean_value or "\\U" in clean_value:
        result = []
        index = 0
        while index < len(clean_value):
            if clean_value.startswith("\\u", index) and index + 6 <= len(clean_value):
                chunk = clean_value[index + 2:index + 6]
                if _HEX_RE.fullmatch(chunk):
                    result.append(chr(int(chunk, 16)))
                    index += 6
                    continue
            if clean_value.startswith("\\U", index) and index + 10 <= len(clean_value):
                chunk = clean_value[index + 2:index + 10]
                if _HEX_RE.fullmatch(chunk):
                    result.append(chr(int(chunk, 16)))
                    index += 10
                    continue
            result.append(clean_value[index])
            index += 1

        decoded = "".join(result)
        if decoded != clean_value:
            return decoded

    tokens = re.split(r"[\s,;]+", clean_value)
    if all(token.lower().startswith("u+") for token in tokens if token):
        chars = []
        for token in tokens:
            if not token:
                continue
            hex_part = token[2:]
            if not hex_part or not _HEX_RE.fullmatch(hex_part):
                return None
            chars.append(chr(int(hex_part, 16)))
        return "".join(chars) if chars else None

    return None


def _format_file_size(num_bytes: Optional[int]) -> str:
    if num_bytes is None:
        return "Unknown"
    if num_bytes < 1024:
        return f"{num_bytes} B"
    if num_bytes < 1024**2:
        return f"{num_bytes / 1024:.1f} KB"
    if num_bytes < 1024**3:
        return f"{num_bytes / (1024**2):.1f} MB"
    return f"{num_bytes / (1024**3):.1f} GB"


def _extract_file_paths_from_clipboard_text(text: str) -> list[str]:
    paths: list[str] = []
    for raw in text.splitlines():
        candidate = raw.strip()
        if not candidate:
            continue

        if candidate.startswith("file:"):
            try:
                from PyQt6.QtCore import QUrl
            except Exception:
                continue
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


class _CollapsibleConversionSection(QWidget):
    def __init__(
        self,
        title: str,
        fields: tuple[tuple[str, str], ...],
        copy_callback: Callable[[str, str], None],
        parent=None,
    ):
        super().__init__(parent)
        self.display_keys = tuple(key for _, key in fields)
        self.displays: dict[str, QLineEdit] = {}

        section_layout = QVBoxLayout(self)
        section_layout.setContentsMargins(0, 0, 0, 0)
        section_layout.setSpacing(4)

        self.toggle_button = QToolButton()
        self.toggle_button.setText(title)
        self.toggle_button.setCheckable(True)
        self.toggle_button.setChecked(True)
        self.toggle_button.setArrowType(Qt.ArrowType.DownArrow)
        self.toggle_button.setToolButtonStyle(
            Qt.ToolButtonStyle.ToolButtonTextBesideIcon
        )
        self.toggle_button.setSizePolicy(
            QSizePolicy.Policy.Expanding,
            QSizePolicy.Policy.Fixed,
        )
        self.toggle_button.setStyleSheet(CONVERSION_SECTION_STYLE)
        self.toggle_button.setToolTip(f"收起{title}")
        section_layout.addWidget(self.toggle_button)

        self.content_widget = QWidget()
        content_layout = QGridLayout(self.content_widget)
        content_layout.setContentsMargins(8, 4, 0, 8)
        content_layout.setHorizontalSpacing(10)
        content_layout.setVerticalSpacing(8)

        for row_index, (label_text, key) in enumerate(fields):
            label = QLabel(label_text)
            label.setStyleSheet("color: white;")
            label.setAlignment(
                Qt.AlignmentFlag.AlignVCenter | Qt.AlignmentFlag.AlignLeft
            )
            value_display = QLineEdit()
            value_display.setReadOnly(True)
            value_display.setStyleSheet(CONVERSION_STYLE)
            value_display.setToolTip(f"双击复制 {label_text}")
            value_display.mouseDoubleClickEvent = (
                lambda _event,
                label=label_text,
                display=value_display: copy_callback(label, display.text())
            )
            content_layout.addWidget(label, row_index, 0)
            content_layout.addWidget(value_display, row_index, 1)
            self.displays[key] = value_display

        section_layout.addWidget(self.content_widget)
        self.toggle_button.toggled.connect(self.set_expanded)

    def set_expanded(self, expanded: bool) -> None:
        self.content_widget.setVisible(expanded)
        arrow = (
            Qt.ArrowType.DownArrow
            if expanded
            else Qt.ArrowType.RightArrow
        )
        self.toggle_button.setArrowType(arrow)
        action = "收起" if expanded else "展开"
        self.toggle_button.setToolTip(f"{action}{self.toggle_button.text()}")


class CalculatorWidget(QWidget):
    def __init__(self, parent=None, *, clipboard_manager=None):
        super().__init__(parent)
        self.setObjectName("calculator_root")
        self._editor_locked = False
        self._editor_dirty = False
        self._editor_update_in_progress = False
        self._last_source_content = ""
        self._last_source_type = "text"
        self._external_editor_files = []

        # 图片显示区域（包进可滚动容器，放大后可平移查看）。必须在 init_ui
        # 之前创建，因为 init_ui 会把 image_scroll 加入布局。
        self.image_label = QLabel()
        self.image_label.setAlignment(Qt.AlignmentFlag.AlignCenter)

        self.image_scroll = QScrollArea()
        self.image_scroll.setWidgetResizable(False)
        self.image_scroll.setAlignment(Qt.AlignmentFlag.AlignCenter)
        self.image_scroll.setStyleSheet(SCROLL_STYLE)
        self.image_scroll.setMinimumHeight(200)
        self.image_scroll.setSizePolicy(
            QSizePolicy.Policy.Expanding, QSizePolicy.Policy.Expanding
        )
        self.image_scroll.setWidget(self.image_label)
        self.image_scroll.hide()  # 默认隐藏图片区域
        # Ctrl+滚轮缩放图片
        self.image_scroll.viewport().installEventFilter(self)

        # 图片缩放状态：原始全分辨率 pixmap 与当前缩放比例
        self._image_pixmap: Optional[QPixmap] = None
        self._image_scale: float = 1.0

        self.clipboard_manager = clipboard_manager
        self.init_ui()
        # 获取剪贴板引用，但不再监听变化
        self.clipboard = QApplication.clipboard()
        # 移除这行，因为已经在main.py中设置了全局监听
        # self.clipboard.dataChanged.connect(self.on_clipboard_change)

    def init_ui(self):
        root_layout = QVBoxLayout()
        # Align the panel border with the top area's default layout insets.
        left_margin = self.style().pixelMetric(QStyle.PixelMetric.PM_LayoutLeftMargin)
        right_margin = self.style().pixelMetric(QStyle.PixelMetric.PM_LayoutRightMargin)
        root_layout.setContentsMargins(left_margin, 0, right_margin, 0)
        root_layout.setSpacing(0)

        panel = QWidget()
        panel.setObjectName("calculator_panel")
        main_layout = QHBoxLayout(panel)
        main_layout.setContentsMargins(10, 10, 10, 10)

        # Left conversion/decode panel.
        conversion_container = QWidget()
        conversion_layout = QVBoxLayout(conversion_container)
        conversion_layout.setContentsMargins(0, 0, 0, 0)
        conversion_layout.setSpacing(10)

        field_groups = [
            (
                "进制转换",
                (
                    ("Binary", "Binary"),
                    ("Octal", "Octal"),
                    ("Decimal", "Decimal"),
                    ("Hex", "Hex"),
                    ("Bytes", "Bytes"),
                ),
            ),
            (
                "地址转换",
                (
                    ("EVM", "Evm"),
                    ("Tron", "Tron"),
                    ("Tron Hex", "TronHex"),
                ),
            ),
            (
                "字符转码",
                (
                    ("ASCII Codes", "AsciiCodes"),
                    ("ASCII Text", "AsciiText"),
                    ("Unicode Escapes", "UnicodeEscapes"),
                    ("Unicode Text", "UnicodeText"),
                ),
            ),
        ]
        self.number_display_keys = {"Binary", "Octal", "Decimal", "Hex", "Bytes"}
        self.address_display_keys = {"Evm", "Tron", "TronHex"}
        self.codec_display_keys = {
            "AsciiCodes",
            "AsciiText",
            "UnicodeEscapes",
            "UnicodeText",
        }

        self.base_displays = {}
        self.conversion_sections = {}
        for title, fields in field_groups:
            section = _CollapsibleConversionSection(
                title,
                fields,
                self._copy_conversion_result,
            )
            conversion_layout.addWidget(section)
            self.conversion_sections[title] = section
            self.base_displays.update(section.displays)
        self.language_tools = LanguageToolsWidget(
            clipboard_manager=self.clipboard_manager,
        )
        conversion_layout.addWidget(self.language_tools)
        conversion_layout.addStretch()

        self.conversion_scroll = QScrollArea()
        self.conversion_scroll.setObjectName("conversion_scroll")
        self.conversion_scroll.setWidgetResizable(True)
        self.conversion_scroll.setStyleSheet(SCROLL_STYLE)
        self.conversion_scroll.setHorizontalScrollBarPolicy(
            Qt.ScrollBarPolicy.ScrollBarAlwaysOff
        )
        self.conversion_scroll.verticalScrollBar().setStyleSheet(SCROLL_STYLE)
        self.conversion_scroll.horizontalScrollBar().setStyleSheet(SCROLL_STYLE)
        self.conversion_scroll.setWidget(conversion_container)

        # 右侧计算器区域
        calc_container = QWidget()
        calc_layout = QGridLayout(calc_container)
        calc_layout.setSpacing(5)

        # 在 CalculatorWidget 的 init_ui 方法中
        self.result_display = CodeEditor()
        self.result_display.setReadOnly(False)
        # Let the editor yield vertical space when an external window manager
        # temporarily makes the panel shorter. The timestamp row below it must
        # remain inside the calculator instead of being painted over by the
        # editor's fixed minimum height.
        self.result_display.setMinimumHeight(0)
        self.result_display.setSizePolicy(
            QSizePolicy.Policy.Expanding,
            QSizePolicy.Policy.Expanding,
        )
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
        self.file_preview_label = QLabel()
        self.file_preview_label.setFixedSize(52, 52)
        self.file_preview_label.setAlignment(Qt.AlignmentFlag.AlignCenter)
        self.file_preview_label.setStyleSheet("background-color: transparent;")
        self.file_preview_label.hide()
        text_layout.addWidget(self.file_preview_label)
        text_layout.addWidget(self.result_display)
        text_layout.addWidget(self.image_scroll)

        # 创建按钮容器
        button_container = QWidget()
        button_layout = QHBoxLayout(button_container)
        button_layout.setContentsMargins(0, 0, 0, 0)
        button_layout.setSpacing(4)
        button_layout.addStretch()
        button_container.setFixedHeight(28)
        button_container.setStyleSheet(INPUT_STYLE)

        # 统一创建按钮的方式
        def create_button(icon_name, fallback_text=""):
            button = QPushButton()
            icon = QIcon.fromTheme(icon_name)
            if icon.isNull():
                button.setText(fallback_text)
            else:
                button.setIcon(icon)
            button.setFixedSize(26, 22)
            button.setIconSize(QSize(13, 13))
            button.setStyleSheet(EDITOR_TOOLBAR_BUTTON_STYLE)
            return button

        self.editor_lock_button = QPushButton("Follow")
        self.editor_lock_button.setObjectName("editorLockButton")
        self.editor_lock_button.setCheckable(True)
        self.editor_lock_button.setFixedHeight(22)
        self.editor_lock_button.setMinimumWidth(60)
        self.editor_lock_button.setStyleSheet(
            EDITOR_TOOLBAR_BUTTON_STYLE
        )
        self.editor_lock_button.setToolTip("当前会跟随选中或复制的内容")
        self.editor_lock_button.clicked.connect(
            self._on_editor_lock_button_clicked
        )

        self.external_open_button = QPushButton("Open in")
        self.external_open_button.setFixedHeight(22)
        self.external_open_button.setMinimumWidth(72)
        self.external_open_button.setStyleSheet(
            EDITOR_TOOLBAR_BUTTON_STYLE
        )
        self.external_open_button.setToolTip("在 SubEthaEdit 中打开当前文本")
        self.external_open_button.setEnabled(False)
        self.external_open_button.clicked.connect(
            self.open_in_external_editor
        )

        # 使用统一的方法创建按钮
        wrap_button = create_button("format-justify-fill", "↵")
        wrap_button.setCheckable(True)
        wrap_button.clicked.connect(self.toggle_word_wrap)

        copy_button = create_button("edit-copy", "⧉")
        copy_button.clicked.connect(self.copy_text)

        clear_button = create_button("edit-delete", "⌫")
        clear_button.clicked.connect(lambda: self.result_display.clear())

        json_button = create_button("text-x-generic")
        json_button.setText("{}")
        json_button.setIcon(QIcon())
        json_button.setToolTip("JSON 美化（容错）")
        json_button.clicked.connect(self.pretty_json_in_place)

        json_min_button = create_button("text-x-generic")
        json_min_button.setText("}{")
        json_min_button.setIcon(QIcon())
        json_min_button.setToolTip("JSON 压缩（最小化）")
        json_min_button.clicked.connect(self.minify_json_in_place)

        trim_button = create_button("edit-clear")
        trim_button.setText("¶")
        trim_button.setIcon(QIcon())
        trim_button.setToolTip("去除多余空白")
        trim_button.clicked.connect(self.trim_in_place)

        # 图片缩放按钮（仅在预览图片时显示）
        self.zoom_out_button = create_button("zoom-out")
        self.zoom_out_button.setText("－")
        self.zoom_out_button.setIcon(QIcon())
        self.zoom_out_button.setToolTip("缩小")
        self.zoom_out_button.clicked.connect(self.zoom_out_image)

        self.zoom_reset_button = create_button("zoom-fit-best")
        self.zoom_reset_button.setText("⊡")
        self.zoom_reset_button.setIcon(QIcon())
        self.zoom_reset_button.setToolTip("还原（适应窗口）")
        self.zoom_reset_button.clicked.connect(self.reset_image_zoom)

        self.zoom_in_button = create_button("zoom-in")
        self.zoom_in_button.setText("＋")
        self.zoom_in_button.setIcon(QIcon())
        self.zoom_in_button.setToolTip("放大")
        self.zoom_in_button.clicked.connect(self.zoom_in_image)

        self.editor_icon_buttons = [
            wrap_button,
            json_button,
            json_min_button,
            trim_button,
            self.zoom_out_button,
            self.zoom_reset_button,
            self.zoom_in_button,
            copy_button,
            clear_button,
        ]
        self.editor_toolbar_buttons = [
            self.editor_lock_button,
            self.external_open_button,
            *self.editor_icon_buttons,
        ]

        # 添加按钮到按钮容器
        for button in self.editor_toolbar_buttons:
            button_layout.addWidget(button)

        self.result_display.textChanged.connect(
            self._on_editor_text_changed
        )
        self._set_zoom_controls_visible(False)

        # 将文本框和按钮容器添加到主容器
        input_layout.addWidget(text_container)
        input_layout.addWidget(button_container)

        stack_widget = QWidget()
        stack_widget.setLayout(QVBoxLayout())
        stack_widget.layout().setContentsMargins(0, 0, 0, 0)
        stack_widget.layout().addWidget(input_container)
        stack_widget.setMinimumHeight(0)
        stack_widget.setSizePolicy(
            QSizePolicy.Policy.Expanding,
            QSizePolicy.Policy.Expanding,
        )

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
        date_container.setSizePolicy(
            QSizePolicy.Policy.Expanding,
            QSizePolicy.Policy.Fixed,
        )
        date_layout.addWidget(timestamp_container)
        date_layout.addWidget(utc_container)

        calc_layout.addWidget(date_container, 5, 0, 1, 4)
        for row in range(5):
            calc_layout.setRowStretch(row, 1)
        calc_layout.setRowStretch(5, 0)

        # 设置左右区域的比例（1:1）
        main_layout.addWidget(self.conversion_scroll)
        main_layout.addWidget(calc_container)
        main_layout.setStretch(0, 1)  # 左侧占比
        main_layout.setStretch(1, 1)  # 右侧占比
        root_layout.addWidget(panel)
        self.setLayout(root_layout)

    def update_from_clipboard(
        self,
        content=None,
        content_type=None,
        *,
        force_editor=False,
        item_id=None,
        content_hash=None,
    ):
        """Update live conversions and, unless locked, the editor preview."""
        if content is None:
            text = self.clipboard.text()
            if text:
                content = text
                content_type = "text"
            elif self.clipboard.mimeData().hasImage():
                content = self.clipboard.image()
                content_type = "image-pixmap"
            else:
                content = ""
                content_type = "text"

        normalized_type = content_type or "text"
        self._last_source_content = content
        self._last_source_type = normalized_type
        self.language_tools.set_source(
            content,
            normalized_type,
            item_id=item_id,
            content_hash=content_hash,
        )
        self.on_clipboard_change(
            self._conversion_source_text(content, normalized_type)
        )

        if self._editor_locked and not force_editor:
            return

        if force_editor:
            self._set_editor_locked(False)

        self._apply_source_to_editor(content, normalized_type)
        self._editor_dirty = False

    def _conversion_source_text(self, content, content_type: str) -> str:
        if content_type in {"image", "image-pixmap"}:
            return ""
        text = content if isinstance(content, str) else ""
        if (
            content_type in {"file-promise", "url"}
            and _extract_file_paths_from_clipboard_text(text)
        ):
            return ""
        return text

    def _apply_source_to_editor(self, content, content_type: str) -> None:
        self.file_preview_label.hide()

        if content_type == "image-pixmap":
            self.display_image(content)
            return

        if content_type == "image":
            try:
                pixmap = decode_image_payload_to_pixmap(content or "")
                if pixmap is None or pixmap.isNull():
                    raise ValueError("Invalid image payload")
                self.display_image(pixmap)
            except Exception:
                logger.exception("Failed to decode image content")
                self._replace_editor_text(
                    "无法显示图片内容",
                    read_only=False,
                )
            return

        text = content if isinstance(content, str) else ""
        if content_type in {"file-promise", "url"}:
            paths = _extract_file_paths_from_clipboard_text(text)
            if paths:
                self._show_file_preview(paths)
                return

        self._replace_editor_text(text, read_only=False)

    def _show_file_preview(self, paths: list[str]) -> None:
        from PyQt6.QtCore import QFileInfo

        provider = QFileIconProvider()
        icon = provider.icon(QFileInfo(paths[0]))
        pixmap = icon.pixmap(QSize(48, 48))
        if not pixmap.isNull():
            self.file_preview_label.setPixmap(pixmap)
            self.file_preview_label.show()

        entries = []
        for path in paths:
            try:
                size = os.path.getsize(path)
            except OSError:
                size = None
            entries.append(f"Path: {path}\nSize: {_format_file_size(size)}")

        self._replace_editor_text(
            "\n\n".join(entries),
            read_only=True,
        )

    def _replace_editor_text(self, text: str, *, read_only: bool) -> None:
        self._editor_update_in_progress = True
        try:
            self.result_display.setReadOnly(read_only)
            self.result_display.setPlainText(text)
        finally:
            self._editor_update_in_progress = False
        self.result_display.show()
        self._hide_image()
        self._sync_external_open_button()

    def display_image(self, pixmap):
        """显示图片，并启用放大 / 缩小 / 还原。"""
        if isinstance(pixmap, QImage):
            pixmap = QPixmap.fromImage(pixmap)
        if pixmap is None or pixmap.isNull():
            return

        # 缓存原始全分辨率图，缩放始终基于它，避免反复缩放导致画质损失。
        self._image_pixmap = pixmap
        self.result_display.hide()
        self.file_preview_label.hide()
        self.image_scroll.show()
        self.external_open_button.setEnabled(False)
        self._set_zoom_controls_visible(True)
        self._image_scale = self._fit_scale()
        self._render_image()

    def _fit_scale(self) -> float:
        """适应窗口的缩放比例（不放大超过原始尺寸）。"""
        if self._image_pixmap is None:
            return 1.0
        area = self.image_scroll.viewport().size()
        avail_w = area.width() or self.result_display.width() or 400
        avail_h = area.height() or self.result_display.height() or 240
        pw = self._image_pixmap.width() or 1
        ph = self._image_pixmap.height() or 1
        scale = min(avail_w / pw, avail_h / ph)
        if scale <= 0:
            return 1.0
        return min(scale, 1.0)

    def _render_image(self) -> None:
        if self._image_pixmap is None:
            return
        pw = max(1, int(self._image_pixmap.width() * self._image_scale))
        ph = max(1, int(self._image_pixmap.height() * self._image_scale))
        scaled = self._image_pixmap.scaled(
            pw,
            ph,
            Qt.AspectRatioMode.KeepAspectRatio,
            Qt.TransformationMode.SmoothTransformation,
        )
        self.image_label.setPixmap(scaled)
        self.image_label.resize(scaled.size())
        pct = int(round(self._image_scale * 100))
        self.zoom_reset_button.setToolTip(f"还原（适应窗口）· 当前 {pct}%")

    def _apply_zoom(self, scale: float) -> None:
        if self._image_pixmap is None:
            return
        self._image_scale = max(0.05, min(8.0, scale))
        self._render_image()

    def zoom_in_image(self) -> None:
        self._apply_zoom(self._image_scale * 1.25)

    def zoom_out_image(self) -> None:
        self._apply_zoom(self._image_scale / 1.25)

    def reset_image_zoom(self) -> None:
        if self._image_pixmap is None:
            return
        self._image_scale = self._fit_scale()
        self._render_image()

    def _set_zoom_controls_visible(self, visible: bool) -> None:
        for button in (
            self.zoom_out_button,
            self.zoom_reset_button,
            self.zoom_in_button,
        ):
            button.setVisible(visible)

    def _hide_image(self) -> None:
        """切换到文本/文件预览时收起图片区域与缩放控件。"""
        self.image_scroll.hide()
        self._set_zoom_controls_visible(False)
        self._image_pixmap = None

    def eventFilter(self, obj, event):
        if (
            obj is self.image_scroll.viewport()
            and event.type() == QEvent.Type.Wheel
            and self._image_pixmap is not None
            and event.modifiers() & Qt.KeyboardModifier.ControlModifier
        ):
            delta = event.angleDelta().y()
            if delta > 0:
                self.zoom_in_image()
            elif delta < 0:
                self.zoom_out_image()
            return True
        return super().eventFilter(obj, event)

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

        self.update_address_displays(text)
        self.update_codec_displays(text)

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
            self.base_displays["Binary"].setText(bin(num)[2:])  # 移除 '0b' 前缀

            # 八进制显示
            self.base_displays["Octal"].setText(oct(num)[2:])  # 移除 '0o' 前缀

            # 十进制显示
            self.base_displays["Decimal"].setText(str(num))

            # 十六进制显示
            self.base_displays["Hex"].setText(
                hex(num)[2:].upper()
            )  # 移除 '0x' 前缀并转为大写

            if num >= 0:
                byte_length = max(1, (num.bit_length() + 7) // 8)
                encoded = num.to_bytes(byte_length, byteorder="big")
                self.base_displays["Bytes"].setText(
                    " ".join(f"{byte:02X}" for byte in encoded)
                )
        except Exception:
            for key in self.number_display_keys:
                display = self.base_displays.get(key)
                if display is not None:
                    display.clear()

    def update_address_displays(self, text: str) -> None:
        value = text.strip()
        if not value:
            return

        tron_payload = _parse_tron_base58(value) or _parse_tron_hex(value)
        if tron_payload is not None:
            evm_bytes = tron_payload[1:]
            self.base_displays["Evm"].setText(f"0x{evm_bytes.hex()}")
            self.base_displays["TronHex"].setText(tron_payload.hex().upper())
            self.base_displays["Tron"].setText(_base58check_encode(tron_payload))
            return

        evm_bytes = _parse_evm_address(value)
        if evm_bytes is None:
            return

        tron_payload = b"\x41" + evm_bytes
        self.base_displays["Evm"].setText(f"0x{evm_bytes.hex()}")
        self.base_displays["TronHex"].setText(tron_payload.hex().upper())
        self.base_displays["Tron"].setText(_base58check_encode(tron_payload))

    def update_codec_displays(self, text: str) -> None:
        max_chars = 128
        sample = text[:max_chars]
        if sample:
            self.base_displays["UnicodeEscapes"].setText(
                "".join(
                    (
                        f"\\u{ord(char):04X}"
                        if ord(char) <= 0xFFFF
                        else f"\\U{ord(char):08X}"
                    )
                    for char in sample
                )
            )

        if sample.isascii():
            self.base_displays["AsciiCodes"].setText(
                " ".join(str(ord(char)) for char in sample)
            )

        decoded_ascii = _decode_ascii_codes(text)
        if decoded_ascii is not None:
            self.base_displays["AsciiText"].setText(
                _escape_control_characters(decoded_ascii)
            )

        decoded_unicode = _decode_unicode_escapes(text)
        if decoded_unicode is not None:
            self.base_displays["UnicodeText"].setText(
                _escape_control_characters(decoded_unicode)
            )

    def _copy_conversion_result(self, label: str, text: str) -> None:
        if not text:
            return
        clipboard = QApplication.clipboard()
        previously_blocked = clipboard.signalsBlocked()
        clipboard.blockSignals(True)
        try:
            clipboard.setText(text)
        finally:
            clipboard.blockSignals(previously_blocked)
        self._show_toast(f"已复制 {label}", 1400)

    def _on_editor_text_changed(self) -> None:
        self._sync_external_open_button()
        if self._editor_update_in_progress:
            return
        self._editor_dirty = True
        if self._editor_locked:
            return
        self._set_editor_locked(True)
        self._show_toast("编辑区已自动锁定", 1600)

    def _sync_external_open_button(self) -> None:
        has_text = bool(self.result_display.toPlainText().strip())
        self.external_open_button.setEnabled(
            not self.result_display.isHidden() and has_text
        )

    def _set_editor_locked(self, locked: bool) -> None:
        self._editor_locked = locked
        self.editor_lock_button.blockSignals(True)
        try:
            self.editor_lock_button.setChecked(locked)
            self.editor_lock_button.setText(
                "Locked" if locked else "Follow"
            )
            tooltip = (
                "编辑区已锁定，不会被选中或复制的内容覆盖"
                if locked
                else "当前会跟随选中或复制的内容"
            )
            self.editor_lock_button.setToolTip(tooltip)
        finally:
            self.editor_lock_button.blockSignals(False)

    def _on_editor_lock_button_clicked(self, checked: bool) -> None:
        if checked:
            self._set_editor_locked(True)
            return

        self._set_editor_locked(False)

    def release_editor_lock(self) -> None:
        """Return the editor to clipboard-follow mode."""
        self._set_editor_locked(False)
        self._editor_dirty = False

    def open_in_external_editor(self) -> None:
        text = self.result_display.toPlainText()
        if not text.strip():
            self._show_toast("当前没有可打开的文本", 1500)
            return
        if not os.path.isdir(_SUBETHAEDIT_APP_PATH):
            QMessageBox.warning(
                self,
                "无法打开",
                "未找到 SubEthaEdit，请确认应用已安装。",
            )
            return

        snapshot = None
        try:
            suffix = self._external_editor_suffix(text)
            snapshot = tempfile.NamedTemporaryFile(
                mode="w+",
                encoding="utf-8",
                prefix="devbox-editor-",
                suffix=suffix,
            )
            snapshot.write(text)
            snapshot.flush()
            subprocess.run(
                [
                    "open",
                    "-a",
                    _SUBETHAEDIT_APP_PATH,
                    snapshot.name,
                ],
                check=True,
                capture_output=True,
                text=True,
            )
            self._external_editor_files.append(snapshot)
            self.release_editor_lock()
            self._show_toast("已在 SubEthaEdit 中打开", 1600)
        except (OSError, subprocess.CalledProcessError):
            logger.exception("Failed to open editor content in SubEthaEdit")
            if snapshot is not None:
                snapshot.close()
            QMessageBox.critical(
                self,
                "打开失败",
                "无法在 SubEthaEdit 中打开当前内容。",
            )

    @staticmethod
    def _external_editor_suffix(text: str) -> str:
        try:
            parsed = json.loads(text)
        except json.JSONDecodeError:
            return ".txt"
        return ".json" if isinstance(parsed, (dict, list)) else ".txt"

    def _show_toast(self, message: str, duration: int) -> None:
        from ui.toast import ToastNotification

        ToastNotification(message, self, duration).show_toast()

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

    def pretty_json_in_place(self):
        text = self.result_display.toPlainText()
        if not text or not text.strip():
            return

        result = pretty_json_tolerant(text)

        if result.parsed_segments == 0:
            from ui.toast import ToastNotification
            ToastNotification("未找到可解析的 JSON 片段", self, 1800).show_toast()
            return

        self.result_display.setPlainText(result.text)

        if not result.fully_parsed:
            from ui.toast import ToastNotification
            msg = (
                f"已美化 {result.parsed_segments} 段，"
                f"{result.failed_segments} 段未能解析（保留原样）"
            )
            ToastNotification(msg, self, 2200).show_toast()

    def minify_json_in_place(self):
        text = self.result_display.toPlainText()
        if not text or not text.strip():
            return

        result = minify_json_tolerant(text)
        if result.parsed_segments == 0:
            from ui.toast import ToastNotification
            ToastNotification("未找到可解析的 JSON 片段", self, 1800).show_toast()
            return

        self.result_display.setPlainText(result.text)

        if not result.fully_parsed:
            from ui.toast import ToastNotification
            msg = (
                f"已压缩 {result.parsed_segments} 段，"
                f"{result.failed_segments} 段未能解析（保留原样）"
            )
            ToastNotification(msg, self, 2200).show_toast()

    def trim_in_place(self):
        text = self.result_display.toPlainText()
        if not text or not text.strip():
            return

        cleaned = normalize_whitespace(text)
        if cleaned == text:
            from ui.toast import ToastNotification
            ToastNotification("没有多余空白可清理", self, 1500).show_toast()
            return

        self.result_display.setPlainText(cleaned)
