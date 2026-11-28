"""Lazy local translation and screenshot text-extraction controls."""

import hashlib
import re
import threading
from datetime import datetime
from typing import Optional

from PyQt6.QtCore import QObject, QRunnable, Qt, QThreadPool, pyqtSignal
from PyQt6.QtWidgets import (
    QApplication,
    QHBoxLayout,
    QLabel,
    QPlainTextEdit,
    QPushButton,
    QSizePolicy,
    QToolButton,
    QVBoxLayout,
    QWidget,
)

from core.clipboard.image_payload import (
    decode_image_payload_to_pixmap,
    pixmap_to_png_bytes,
)
from core.database.models import ImageTextExtraction
from core.services.ocr import AppleVisionOCRService
from core.services.translation import AppleTranslationService, TranslationResult
from ui.styles import (
    CONVERSION_SECTION_STYLE,
    EDITOR_TOOLBAR_BUTTON_STYLE,
    EDITOR_STYLE,
)

_HAN_RE = re.compile(r"[\u3400-\u4DBF\u4E00-\u9FFF]")


class _TaskSignals(QObject):
    finished = pyqtSignal(str, int, object)
    failed = pyqtSignal(str, int, str)


class _CancellableTask(QRunnable):
    def __init__(self, kind: str, token: int, function):
        super().__init__()
        self.kind = kind
        self.token = token
        self.function = function
        self.cancel_event = threading.Event()
        self.signals = _TaskSignals()

    def cancel(self) -> None:
        self.cancel_event.set()

    def run(self) -> None:
        if self.cancel_event.is_set():
            return
        try:
            result = self.function(self.cancel_event)
        except Exception as exc:
            if not self.cancel_event.is_set():
                self.signals.failed.emit(
                    self.kind,
                    self.token,
                    str(exc),
                )
            return
        if not self.cancel_event.is_set():
            self.signals.finished.emit(self.kind, self.token, result)


class _ToolSection(QWidget):
    def __init__(self, title: str, parent=None):
        super().__init__(parent)
        layout = QVBoxLayout(self)
        layout.setContentsMargins(8, 0, 0, 0)
        layout.setSpacing(5)

        self.toggle_button = QToolButton()
        self.toggle_button.setText(title)
        self.toggle_button.setCheckable(True)
        self.toggle_button.setChecked(False)
        self.toggle_button.setArrowType(Qt.ArrowType.RightArrow)
        self.toggle_button.setToolButtonStyle(
            Qt.ToolButtonStyle.ToolButtonTextBesideIcon
        )
        self.toggle_button.setSizePolicy(
            QSizePolicy.Policy.Expanding,
            QSizePolicy.Policy.Fixed,
        )
        self.toggle_button.setStyleSheet(CONVERSION_SECTION_STYLE)
        layout.addWidget(self.toggle_button)

        self.content = QWidget()
        content_layout = QVBoxLayout(self.content)
        content_layout.setContentsMargins(10, 3, 0, 8)
        content_layout.setSpacing(5)

        self.status_label = QLabel("展开后按需计算")
        self.status_label.setWordWrap(True)
        self.status_label.setStyleSheet("color: rgba(255, 255, 255, 0.66);")
        content_layout.addWidget(self.status_label)

        self.result_display = QPlainTextEdit()
        self.result_display.setReadOnly(True)
        self.result_display.setMinimumHeight(92)
        self.result_display.setMaximumHeight(150)
        self.result_display.setStyleSheet(EDITOR_STYLE)
        content_layout.addWidget(self.result_display)

        action_layout = QHBoxLayout()
        action_layout.setContentsMargins(0, 0, 0, 0)
        action_layout.addStretch()
        self.copy_button = QPushButton("复制结果")
        self.copy_button.setStyleSheet(EDITOR_TOOLBAR_BUTTON_STYLE)
        self.copy_button.setEnabled(False)
        action_layout.addWidget(self.copy_button)
        content_layout.addLayout(action_layout)

        self.content.hide()
        layout.addWidget(self.content)
        self.toggle_button.toggled.connect(self._set_expanded)

    def _set_expanded(self, expanded: bool) -> None:
        self.content.setVisible(expanded)
        self.toggle_button.setArrowType(
            Qt.ArrowType.DownArrow if expanded else Qt.ArrowType.RightArrow
        )

    def set_result(self, text: str, status: str) -> None:
        self.result_display.setPlainText(text)
        self.status_label.setText(status)
        self.copy_button.setEnabled(bool(text))

    def set_status(self, status: str) -> None:
        self.status_label.setText(status)

    def clear(self, status: str = "展开后按需计算") -> None:
        self.set_result("", status)


class LanguageToolsWidget(QWidget):
    def __init__(
        self,
        *,
        clipboard_manager=None,
        ocr_service=None,
        translation_service=None,
        parent=None,
    ):
        super().__init__(parent)
        self.clipboard_manager = clipboard_manager
        self.ocr_service = ocr_service or AppleVisionOCRService()
        self.translation_service = (
            translation_service or AppleTranslationService()
        )
        self.thread_pool = QThreadPool.globalInstance()
        self._tasks: dict[str, _CancellableTask] = {}
        self._task_tokens = {"translation": 0, "ocr": 0}
        self._content = ""
        self._content_type = "text"
        self._item_id: Optional[int] = None
        self._content_hash = ""
        self._translation_swapped = False

        root = QVBoxLayout(self)
        root.setContentsMargins(0, 0, 0, 0)
        root.setSpacing(5)

        self.group_toggle = QToolButton()
        self.group_toggle.setText("语言与识别")
        self.group_toggle.setCheckable(True)
        self.group_toggle.setChecked(False)
        self.group_toggle.setArrowType(Qt.ArrowType.RightArrow)
        self.group_toggle.setToolButtonStyle(
            Qt.ToolButtonStyle.ToolButtonTextBesideIcon
        )
        self.group_toggle.setSizePolicy(
            QSizePolicy.Policy.Expanding,
            QSizePolicy.Policy.Fixed,
        )
        self.group_toggle.setStyleSheet(CONVERSION_SECTION_STYLE)
        root.addWidget(self.group_toggle)

        self.group_content = QWidget()
        group_layout = QVBoxLayout(self.group_content)
        group_layout.setContentsMargins(0, 0, 0, 0)
        group_layout.setSpacing(5)

        self.translation_section = _ToolSection("翻译")
        direction_layout = QHBoxLayout()
        direction_layout.setContentsMargins(0, 0, 0, 0)
        self.translation_direction_label = QLabel("自动判断中英方向")
        self.translation_direction_label.setStyleSheet("color: white;")
        direction_layout.addWidget(self.translation_direction_label)
        direction_layout.addStretch()
        self.translation_swap_button = QPushButton("交换")
        self.translation_swap_button.setStyleSheet(EDITOR_TOOLBAR_BUTTON_STYLE)
        direction_layout.addWidget(self.translation_swap_button)
        self.translation_section.content.layout().insertLayout(0, direction_layout)
        group_layout.addWidget(self.translation_section)

        self.ocr_section = _ToolSection("图片文字提取")
        group_layout.addWidget(self.ocr_section)

        self.group_content.hide()
        root.addWidget(self.group_content)

        self.group_toggle.toggled.connect(self._on_group_toggled)
        self.translation_section.toggle_button.toggled.connect(
            lambda _checked: self._on_section_toggled("translation")
        )
        self.ocr_section.toggle_button.toggled.connect(
            lambda _checked: self._on_section_toggled("ocr")
        )
        self.translation_swap_button.clicked.connect(
            self._swap_translation_direction
        )
        self.translation_section.copy_button.clicked.connect(
            lambda: self._copy_result(self.translation_section)
        )
        self.ocr_section.copy_button.clicked.connect(
            lambda: self._copy_result(self.ocr_section)
        )

    def set_source(
        self,
        content,
        content_type: str,
        *,
        item_id: Optional[int],
        content_hash: Optional[str],
    ) -> None:
        self._cancel_all_tasks()
        self._content = content if isinstance(content, str) else ""
        self._content_type = content_type or "text"
        self._item_id = item_id
        self._content_hash = content_hash or ""
        if (
            not self._content_hash
            and self._content_type == "image"
            and self._content
        ):
            self._content_hash = hashlib.sha256(
                self._content.encode("utf-8")
            ).hexdigest()
        self._translation_swapped = False
        self.translation_section.clear()
        self.ocr_section.clear()
        self._update_direction_label()
        self._start_eligible_tasks()

    def _on_group_toggled(self, expanded: bool) -> None:
        self.group_content.setVisible(expanded)
        self.group_toggle.setArrowType(
            Qt.ArrowType.DownArrow if expanded else Qt.ArrowType.RightArrow
        )
        if expanded:
            self._start_eligible_tasks()
        else:
            self._cancel_all_tasks()

    def _on_section_toggled(self, kind: str) -> None:
        if self._section_active(kind):
            self._start_task(kind)
        else:
            self._cancel_task(kind)

    def _start_eligible_tasks(self) -> None:
        for kind in ("translation", "ocr"):
            if self._section_active(kind):
                self._start_task(kind)

    def _section_active(self, kind: str) -> bool:
        section = (
            self.translation_section if kind == "translation" else self.ocr_section
        )
        return (
            self.isVisible()
            and self.group_toggle.isChecked()
            and section.toggle_button.isChecked()
        )

    def _start_task(self, kind: str) -> None:
        self._cancel_task(kind)
        token = self._task_tokens[kind]
        if kind == "translation":
            self._start_translation(token)
        else:
            self._start_ocr(token)

    def _start_translation(self, token: int) -> None:
        if self._content_type not in {"text", "url"}:
            self.translation_section.clear("请选择文本内容")
            return
        text = self._content.strip()
        if not text:
            self.translation_section.clear("当前文本为空")
            return

        source, target = self._translation_languages()
        self.translation_section.clear("正在使用 Apple 本地翻译…")
        task = _CancellableTask(
            "translation",
            token,
            lambda cancel_event: self.translation_service.translate(
                text=text,
                source_language=source,
                target_language=target,
                request_id=token,
                cancel_event=cancel_event,
            ),
        )
        self._start_runnable(task)

    def _start_ocr(self, token: int) -> None:
        if self._content_type != "image":
            self.ocr_section.clear("请选择图片或截图")
            return
        if not self._content_hash:
            self.ocr_section.clear("图片缺少内容哈希，无法缓存识别结果")
            return

        if self.clipboard_manager is not None:
            cached = self.clipboard_manager.get_image_text_extraction(
                self._content_hash
            )
            if cached is not None:
                self.ocr_section.set_result(
                    cached.text,
                    "已读取本地识别结果"
                    if cached.text
                    else "本地记录：未识别到文字",
                )
                return

        pixmap = decode_image_payload_to_pixmap(self._content)
        png_bytes = pixmap_to_png_bytes(pixmap) if pixmap is not None else None
        if not png_bytes:
            self.ocr_section.clear("无法读取当前图片")
            return

        self.ocr_section.clear("正在使用 Apple Vision 提取文字…")
        task = _CancellableTask(
            "ocr",
            token,
            lambda _cancel_event: self.ocr_service.recognize_png(png_bytes),
        )
        self._start_runnable(task)

    def _start_runnable(self, task: _CancellableTask) -> None:
        task.signals.finished.connect(self._on_task_finished)
        task.signals.failed.connect(self._on_task_failed)
        self._tasks[task.kind] = task
        self.thread_pool.start(task)

    def _on_task_finished(self, kind: str, token: int, result) -> None:
        if token != self._task_tokens[kind] or not self._section_active(kind):
            return
        self._tasks.pop(kind, None)
        if kind == "translation":
            self._apply_translation_result(result)
            return

        text = result.text
        if self.clipboard_manager is not None and self._content_hash:
            self.clipboard_manager.save_image_text_extraction(
                ImageTextExtraction(
                    content_hash=self._content_hash,
                    text=text,
                    engine=result.engine,
                    engine_version=result.engine_version,
                    updated_at=datetime.now(),
                )
            )
        self.ocr_section.set_result(
            text,
            "文字提取完成" if text else "未识别到文字",
        )

    def _apply_translation_result(self, result: TranslationResult) -> None:
        if result.status == "ok":
            self.translation_section.set_result(result.text, "翻译完成")
        elif result.status == "cancelled":
            self.translation_section.clear("翻译已取消")
        elif result.status == "unsupported":
            self.translation_section.clear("当前系统不支持中英本地翻译")
        elif result.status == "download_required":
            self.translation_section.clear("需要先下载中英翻译语言包")
        else:
            self.translation_section.clear(result.error or "翻译失败")

    def _on_task_failed(self, kind: str, token: int, message: str) -> None:
        if token != self._task_tokens[kind] or not self._section_active(kind):
            return
        self._tasks.pop(kind, None)
        section = (
            self.translation_section if kind == "translation" else self.ocr_section
        )
        section.clear(message or "处理失败")

    def _cancel_task(self, kind: str) -> None:
        self._task_tokens[kind] += 1
        task = self._tasks.pop(kind, None)
        if task is not None:
            task.cancel()

    def _cancel_all_tasks(self) -> None:
        for kind in tuple(self._tasks):
            self._cancel_task(kind)

    def _translation_languages(self) -> tuple[str, str]:
        chinese_source = bool(_HAN_RE.search(self._content))
        if self._translation_swapped:
            chinese_source = not chinese_source
        return ("zh-Hans", "en") if chinese_source else ("en", "zh-Hans")

    def _update_direction_label(self) -> None:
        source, _target = self._translation_languages()
        self.translation_direction_label.setText(
            "中 → 英" if source == "zh-Hans" else "英 → 中"
        )

    def _swap_translation_direction(self) -> None:
        self._translation_swapped = not self._translation_swapped
        self._update_direction_label()
        if self._section_active("translation"):
            self._start_task("translation")

    @staticmethod
    def _copy_result(section: _ToolSection) -> None:
        text = section.result_display.toPlainText()
        if text:
            QApplication.clipboard().setText(text)

    def hideEvent(self, event) -> None:
        self._cancel_all_tasks()
        super().hideEvent(event)

    def showEvent(self, event) -> None:
        super().showEvent(event)
        self._start_eligible_tasks()
