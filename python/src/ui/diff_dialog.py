import difflib
from dataclasses import dataclass

from PyQt6.QtCore import Qt
from PyQt6.QtGui import QColor, QKeySequence, QShortcut, QTextCharFormat, QTextCursor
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
_BG_PAD = QColor(0, 0, 0, 18)
_BG_INTRA = QColor(220, 40, 40, 150)


@dataclass
class _DisplayRow:
    left_text: str
    right_text: str
    left_kind: str   # 'equal' | 'replace' | 'delete' | 'pad'
    right_kind: str  # 'equal' | 'replace' | 'insert' | 'pad'


class DiffDialog(QDialog):
    def __init__(self, left_text: str, right_text: str, parent=None,
                 left_title: str = "拖动项", right_title: str = "被覆盖项"):
        super().__init__(parent)
        self.setWindowTitle("文本对比")
        self.setStyleSheet(DIALOG_STYLE)
        self.resize(900, 560)

        self._syncing_v = False
        self._syncing_h = False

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
        self._setup_scroll_sync()

        QShortcut(QKeySequence.StandardKey.Close, self, self.close)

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

    @staticmethod
    def _build_rows(left_lines: list[str], right_lines: list[str]) -> list[_DisplayRow]:
        rows: list[_DisplayRow] = []
        sm = difflib.SequenceMatcher(a=left_lines, b=right_lines, autojunk=False)
        for tag, i1, i2, j1, j2 in sm.get_opcodes():
            if tag == "equal":
                for off in range(i2 - i1):
                    rows.append(_DisplayRow(
                        left_lines[i1 + off], right_lines[j1 + off], "equal", "equal"
                    ))
            elif tag == "replace":
                m, n = i2 - i1, j2 - j1
                common = min(m, n)
                for off in range(common):
                    rows.append(_DisplayRow(
                        left_lines[i1 + off], right_lines[j1 + off],
                        "replace", "replace",
                    ))
                if m > n:
                    for off in range(common, m):
                        rows.append(_DisplayRow(
                            left_lines[i1 + off], "", "replace", "pad"
                        ))
                elif n > m:
                    for off in range(common, n):
                        rows.append(_DisplayRow(
                            "", right_lines[j1 + off], "pad", "replace"
                        ))
            elif tag == "delete":
                for off in range(i2 - i1):
                    rows.append(_DisplayRow(
                        left_lines[i1 + off], "", "delete", "pad"
                    ))
            elif tag == "insert":
                for off in range(j2 - j1):
                    rows.append(_DisplayRow(
                        "", right_lines[j1 + off], "pad", "insert"
                    ))
        return rows

    def _populate(self, left: str, right: str) -> None:
        left_lines = left.splitlines() or [""]
        right_lines = right.splitlines() or [""]
        rows = self._build_rows(left_lines, right_lines)

        self.left_edit.setPlainText("\n".join(r.left_text for r in rows))
        self.right_edit.setPlainText("\n".join(r.right_text for r in rows))

        kind_to_color = {
            "equal": None,
            "replace": _BG_REPLACE,
            "delete": _BG_DELETE,
            "insert": _BG_INSERT,
            "pad": _BG_PAD,
        }

        for idx, row in enumerate(rows):
            left_color = kind_to_color[row.left_kind]
            right_color = kind_to_color[row.right_kind]
            if left_color is not None:
                self._paint_line(self.left_edit, idx, left_color)
            if right_color is not None:
                self._paint_line(self.right_edit, idx, right_color)

            if row.left_kind == "replace" and row.right_kind == "replace":
                self._paint_intraline(idx, row.left_text, row.right_text)

    def _paint_intraline(self, row_idx: int, left_text: str, right_text: str) -> None:
        sm = difflib.SequenceMatcher(a=left_text, b=right_text, autojunk=False)
        for tag, i1, i2, j1, j2 in sm.get_opcodes():
            if tag == "equal":
                continue
            if tag in ("replace", "delete"):
                self._paint_range(self.left_edit, row_idx, i1, i2, _BG_INTRA)
            if tag in ("replace", "insert"):
                self._paint_range(self.right_edit, row_idx, j1, j2, _BG_INTRA)

    @staticmethod
    def _paint_line(editor: QPlainTextEdit, line_idx: int, color: QColor) -> None:
        doc = editor.document()
        block = doc.findBlockByNumber(line_idx)
        if not block.isValid():
            return
        fmt = QTextCharFormat()
        fmt.setBackground(color)
        cursor = QTextCursor(doc)
        cursor.setPosition(block.position())
        cursor.setPosition(
            block.position() + max(block.length() - 1, 0),
            QTextCursor.MoveMode.KeepAnchor,
        )
        # Select the full visual width by also covering the trailing newline:
        # we paint via BlockFormat so the bg extends across the whole row.
        block_fmt = block.blockFormat()
        block_fmt.setBackground(color)
        cursor.setBlockFormat(block_fmt)

    @staticmethod
    def _paint_range(editor: QPlainTextEdit, line_idx: int, start: int, end: int,
                     color: QColor) -> None:
        if start >= end:
            return
        doc = editor.document()
        block = doc.findBlockByNumber(line_idx)
        if not block.isValid():
            return
        line_len = max(block.length() - 1, 0)
        start = max(0, min(start, line_len))
        end = max(0, min(end, line_len))
        if start >= end:
            return
        fmt = QTextCharFormat()
        fmt.setBackground(color)
        cursor = QTextCursor(doc)
        cursor.setPosition(block.position() + start)
        cursor.setPosition(block.position() + end, QTextCursor.MoveMode.KeepAnchor)
        cursor.mergeCharFormat(fmt)

    def _setup_scroll_sync(self) -> None:
        l_v = self.left_edit.verticalScrollBar()
        r_v = self.right_edit.verticalScrollBar()
        l_v.valueChanged.connect(lambda v: self._sync_v(r_v, v))
        r_v.valueChanged.connect(lambda v: self._sync_v(l_v, v))

        l_h = self.left_edit.horizontalScrollBar()
        r_h = self.right_edit.horizontalScrollBar()
        l_h.valueChanged.connect(lambda v: self._sync_h(r_h, v))
        r_h.valueChanged.connect(lambda v: self._sync_h(l_h, v))

    def _sync_v(self, target, value: int) -> None:
        if self._syncing_v:
            return
        self._syncing_v = True
        try:
            target.setValue(value)
        finally:
            self._syncing_v = False

    def _sync_h(self, target, value: int) -> None:
        if self._syncing_h:
            return
        self._syncing_h = True
        try:
            target.setValue(value)
        finally:
            self._syncing_h = False
