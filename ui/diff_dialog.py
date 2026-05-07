import difflib

from PyQt6.QtCore import Qt
from PyQt6.QtGui import QColor, QTextCharFormat, QTextCursor
from PyQt6.QtWidgets import (
    QDialog,
    QHBoxLayout,
    QLabel,
    QPlainTextEdit,
    QPushButton,
    QVBoxLayout,
    QWidget,
)

from .styles import DIALOG_STYLE


_BG_INSERT = QColor(48, 160, 90, 70)
_BG_DELETE = QColor(220, 80, 80, 70)
_BG_REPLACE = QColor(220, 180, 60, 70)


class DiffDialog(QDialog):
    def __init__(self, left_text: str, right_text: str, parent=None,
                 left_title: str = "拖动项", right_title: str = "被覆盖项"):
        super().__init__(parent)
        self.setWindowTitle("文本对比")
        self.setStyleSheet(DIALOG_STYLE)
        self.resize(900, 560)

        outer = QVBoxLayout(self)

        header = QHBoxLayout()
        header.addWidget(self._make_header(left_title, "左"))
        header.addSpacing(8)
        header.addWidget(self._make_header(right_title, "右"))
        outer.addLayout(header)

        editors_row = QHBoxLayout()
        self.left_edit = self._make_editor()
        self.right_edit = self._make_editor()
        editors_row.addWidget(self.left_edit)
        editors_row.addSpacing(8)
        editors_row.addWidget(self.right_edit)
        outer.addLayout(editors_row)

        button_row = QHBoxLayout()
        button_row.addStretch()
        close_btn = QPushButton("关闭")
        close_btn.clicked.connect(self.accept)
        button_row.addWidget(close_btn)
        outer.addLayout(button_row)

        self._populate(left_text or "", right_text or "")

    @staticmethod
    def _make_header(title: str, side: str) -> QWidget:
        w = QWidget()
        lay = QHBoxLayout(w)
        lay.setContentsMargins(0, 0, 0, 0)
        tag = QLabel(side)
        tag.setStyleSheet(
            "background:#0A84FF; color:white; padding:1px 6px; border-radius:6px;"
        )
        name = QLabel(title)
        name.setStyleSheet("color:#1f1f1f; font-weight:600;")
        lay.addWidget(tag)
        lay.addWidget(name)
        lay.addStretch()
        return w

    @staticmethod
    def _make_editor() -> QPlainTextEdit:
        edit = QPlainTextEdit()
        edit.setReadOnly(True)
        edit.setLineWrapMode(QPlainTextEdit.LineWrapMode.NoWrap)
        edit.setStyleSheet(
            "QPlainTextEdit { background:#fafafa; color:#1f1f1f;"
            " font-family: Menlo, Consolas, monospace; font-size: 12px;"
            " border: 1px solid #e0e0e0; border-radius: 6px; }"
        )
        return edit

    def _populate(self, left: str, right: str) -> None:
        left_lines = left.splitlines() or [""]
        right_lines = right.splitlines() or [""]
        self.left_edit.setPlainText("\n".join(left_lines))
        self.right_edit.setPlainText("\n".join(right_lines))

        sm = difflib.SequenceMatcher(a=left_lines, b=right_lines, autojunk=False)
        for tag, i1, i2, j1, j2 in sm.get_opcodes():
            if tag == "equal":
                continue
            if tag == "replace":
                self._highlight_lines(self.left_edit, i1, i2, _BG_REPLACE)
                self._highlight_lines(self.right_edit, j1, j2, _BG_REPLACE)
            elif tag == "delete":
                self._highlight_lines(self.left_edit, i1, i2, _BG_DELETE)
            elif tag == "insert":
                self._highlight_lines(self.right_edit, j1, j2, _BG_INSERT)

    @staticmethod
    def _highlight_lines(editor: QPlainTextEdit, start: int, end: int, color: QColor) -> None:
        if start >= end:
            return
        doc = editor.document()
        fmt = QTextCharFormat()
        fmt.setBackground(color)
        cursor = QTextCursor(doc)
        for line_idx in range(start, end):
            block = doc.findBlockByNumber(line_idx)
            if not block.isValid():
                continue
            cursor.setPosition(block.position())
            cursor.setPosition(
                block.position() + block.length() - 1,
                QTextCursor.MoveMode.KeepAnchor,
            )
            cursor.mergeCharFormat(fmt)
