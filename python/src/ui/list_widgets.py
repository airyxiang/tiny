import logging

from PyQt6.QtCore import Qt, QMimeData, QRectF, QSize, QTimer, pyqtSignal
from PyQt6.QtGui import (
    QBrush,
    QColor,
    QDrag,
    QFont,
    QFontMetrics,
    QIcon,
    QPainter,
    QPen,
    QPalette,
)
from PyQt6.QtWidgets import (
    QListView,
    QListWidget,
    QStyledItemDelegate,
    QStyle,
    QStyleOptionViewItem,
)


logger = logging.getLogger(__name__)


ROLE_ITEM_ID = int(Qt.ItemDataRole.UserRole)
ROLE_SUBTITLE = ROLE_ITEM_ID + 1
ROLE_BADGE = ROLE_ITEM_ID + 2
ROLE_PINNED = ROLE_ITEM_ID + 3
ROLE_VIEW_MODE = ROLE_ITEM_ID + 4


class DraggableListWidget(QListWidget):
    COLUMN_COUNT = 3
    LAYOUT_PADDING = 30

    compareRequested = pyqtSignal('qint64', 'qint64')

    def __init__(self, parent=None):
        super().__init__(parent)
        self.setDragEnabled(True)
        self.setAcceptDrops(True)
        self.setDragDropMode(QListWidget.DragDropMode.DragDrop)

        self._last_item_width = None

        self.setFlow(QListWidget.Flow.LeftToRight)
        self.setResizeMode(QListWidget.ResizeMode.Adjust)
        self.setWrapping(True)

        model = self.model()
        model.rowsInserted.connect(self._on_model_changed)
        model.rowsRemoved.connect(self._on_model_changed)
        model.modelReset.connect(self._on_model_changed)

        self._layout_padding = self.LAYOUT_PADDING
        self._auto_column_counts: list[int] | None = None
        self._min_item_width = 1
        self._max_item_width: int | None = None
        self._layout_reschedule_pending = False

    def set_column_count(self, column_count: int) -> None:
        self.COLUMN_COUNT = max(1, int(column_count))
        self._apply_three_column_layout()

    def set_layout_padding(self, padding: int) -> None:
        self._layout_padding = max(0, int(padding))
        self._apply_three_column_layout()

    def set_max_item_width(self, width: int | None) -> None:
        if width is None:
            self._max_item_width = None
        else:
            self._max_item_width = max(1, int(width))
        self._apply_three_column_layout()

    def set_auto_column_counts(
        self,
        column_counts: list[int] | None,
        *,
        min_item_width: int = 240,
    ) -> None:
        if not column_counts:
            self._auto_column_counts = None
            self._min_item_width = 1
            self._apply_three_column_layout()
            return

        normalized = [max(1, int(count)) for count in column_counts]
        self._auto_column_counts = normalized
        self._min_item_width = max(1, int(min_item_width))
        self._apply_three_column_layout()

    def startDrag(self, supportedActions):
        item = self.currentItem()
        if item:
            mimeData = QMimeData()
            preview = str(item.data(ROLE_SUBTITLE) or item.text() or "")
            mimeData.setText(preview)
            item_id = str(item.data(Qt.ItemDataRole.UserRole))
            mimeData.setData('application/x-item-id', item_id.encode())
            drag = QDrag(self)
            drag.setMimeData(mimeData)
            drag.exec(Qt.DropAction.CopyAction | Qt.DropAction.MoveAction)

    def _has_our_payload(self, event) -> bool:
        return event.mimeData().hasFormat('application/x-item-id')

    def dragEnterEvent(self, event):
        if self._has_our_payload(event):
            event.acceptProposedAction()
        else:
            super().dragEnterEvent(event)

    def dragMoveEvent(self, event):
        if self._has_our_payload(event):
            event.acceptProposedAction()
        else:
            super().dragMoveEvent(event)

    def _read_source_id(self, event) -> int | None:
        try:
            qba = event.mimeData().data('application/x-item-id')
            raw = qba.data() if hasattr(qba, "data") else bytes(qba)
            return int(raw.decode())
        except (ValueError, AttributeError, UnicodeDecodeError) as exc:
            logger.debug("dropEvent: source id parse failed: %s", exc)
            return None

    def dropEvent(self, event):
        if not self._has_our_payload(event):
            super().dropEvent(event)
            return

        source_id = self._read_source_id(event)
        if source_id is None:
            logger.info("dropEvent: failed to parse source id from mime")
            event.ignore()
            return

        point = event.position().toPoint()
        target_item = self.itemAt(point)
        if target_item is None:
            # Drop fell on padding/spacing — use the nearest row instead.
            row = self.indexAt(point).row()
            if row >= 0:
                target_item = self.item(row)

        if target_item is None:
            logger.debug("dropEvent: no item under drop point %s", point)
            event.ignore()
            return

        target_id = target_item.data(Qt.ItemDataRole.UserRole)
        if not isinstance(target_id, int):
            logger.debug("dropEvent: target_id is not int: %r", target_id)
            event.ignore()
            return
        if target_id == source_id:
            logger.debug("dropEvent: source == target (%s), ignored", target_id)
            event.ignore()
            return

        event.acceptProposedAction()
        self.compareRequested.emit(source_id, target_id)

    def resizeEvent(self, event):
        super().resizeEvent(event)
        self._apply_three_column_layout()

    def _on_model_changed(self, *_args):
        self._apply_three_column_layout()

    def _apply_three_column_layout(self) -> None:
        viewport_width = self.viewport().width() or self.width()
        if viewport_width <= 0 or self.COLUMN_COUNT <= 0:
            if not self._layout_reschedule_pending:
                self._layout_reschedule_pending = True
                QTimer.singleShot(0, self._apply_three_column_layout)
            return

        self._layout_reschedule_pending = False
        spacing = self.spacing()
        available_width = max(1, viewport_width - self._layout_padding)

        column_count = self.COLUMN_COUNT
        if self._auto_column_counts:
            chosen = self._auto_column_counts[-1]
            for candidate in self._auto_column_counts:
                candidate_width = max(
                    1,
                    (
                        available_width
                        - spacing * (candidate - 1)
                    )
                    // candidate,
                )
                if candidate_width >= self._min_item_width:
                    chosen = candidate
                    break
            column_count = max(1, chosen)

        available_width -= spacing * (column_count - 1)
        item_width = max(1, available_width // column_count)
        if self._max_item_width is not None:
            item_width = min(item_width, self._max_item_width)
        self._last_item_width = item_width

        max_item_height = 0
        for row in range(self.count()):
            item = self.item(row)
            if item is None:
                continue

            size_hint = item.sizeHint()
            if size_hint.width() == item_width and size_hint.height() > 0:
                max_item_height = max(max_item_height, int(size_hint.height()))
                continue

            item_height = size_hint.height()
            if item_height <= 0:
                item_height = self.sizeHintForRow(row)
            if item_height <= 0:
                item_height = max(self.fontMetrics().height(), self.iconSize().height()) + 20

            item.setSizeHint(QSize(item_width, item_height))
            max_item_height = max(max_item_height, int(item_height))

        if (
            self.viewMode() == QListView.ViewMode.IconMode
            and self.flow() == QListView.Flow.LeftToRight
            and self.isWrapping()
        ):
            target_height = max_item_height or 96
            self.setGridSize(QSize(item_width, target_height))
        else:
            self.setGridSize(QSize())


class ClipboardItemDelegate(QStyledItemDelegate):
    def __init__(self, parent=None):
        super().__init__(parent)
        from ui import tokens

        self._radius = float(tokens.RADIUS_SM)
        self._margin = 2.0
        self._selection_color = QColor(tokens.ACCENT)
        self._text_color = QColor("#1f1f1f")
        self._subtitle_color = QColor("#4A4A4A")
        self._badge_bg = QColor(0, 0, 0, 25)
        self._badge_fg = QColor("#1f1f1f")

    def paint(self, painter, option, index) -> None:
        style_option = QStyleOptionViewItem(option)
        self.initStyleOption(style_option, index)
        style_option.palette.setColor(QPalette.ColorRole.Text, self._text_color)
        style_option.palette.setColor(QPalette.ColorRole.WindowText, self._text_color)

        title = str(index.data(Qt.ItemDataRole.DisplayRole) or "")
        subtitle = str(index.data(ROLE_SUBTITLE) or "")
        badge = str(index.data(ROLE_BADGE) or "")
        pinned = bool(index.data(ROLE_PINNED) or False)
        view_mode = str(index.data(ROLE_VIEW_MODE) or "cards")
        icon = index.data(Qt.ItemDataRole.DecorationRole)

        background = index.data(Qt.ItemDataRole.BackgroundRole)
        if isinstance(background, QBrush):
            brush = background
        elif isinstance(background, QColor):
            brush = QBrush(background)
        else:
            brush = QBrush(Qt.GlobalColor.transparent)

        rect = QRectF(style_option.rect).adjusted(
            self._margin,
            self._margin,
            -self._margin,
            -self._margin,
        )

        painter.save()
        painter.setRenderHint(QPainter.RenderHint.Antialiasing, True)
        painter.setPen(Qt.PenStyle.NoPen)
        painter.setBrush(brush)
        painter.drawRoundedRect(rect, self._radius, self._radius)

        if style_option.state & QStyle.StateFlag.State_Selected:
            overlay = QColor(self._selection_color)
            overlay.setAlpha(50)
            painter.setBrush(overlay)
            painter.drawRoundedRect(rect, self._radius, self._radius)

            border = QPen(self._selection_color)
            border.setWidth(2)
            border.setCosmetic(True)
            painter.setPen(border)
            painter.setBrush(Qt.BrushStyle.NoBrush)
            painter.drawRoundedRect(rect, self._radius, self._radius)

        painter.restore()

        content_rect = rect.adjusted(6.0, 8.0, -8.0, -8.0)

        painter.save()
        painter.setRenderHint(QPainter.RenderHint.Antialiasing, True)

        icon_pixmap = None
        if isinstance(icon, QIcon) and not icon.isNull():
            icon_size = min(44.0, content_rect.height())
            pixmap = icon.pixmap(int(icon_size), int(icon_size))
            if not pixmap.isNull():
                icon_pixmap = pixmap

        if icon_pixmap is not None:
            icon_size = float(icon_pixmap.width())
            icon_rect = QRectF(
                content_rect.left(),
                content_rect.top() + (content_rect.height() - icon_size) / 2.0,
                icon_size,
                icon_size,
            )
            painter.drawPixmap(icon_rect.toRect(), icon_pixmap)
            text_left = icon_rect.right() + 6.0
        else:
            text_left = content_rect.left()

        tag_font = QFont(style_option.font)
        tag_font.setPointSize(max(8, tag_font.pointSize() - 2))
        tag_metrics = QFontMetrics(tag_font)
        tag_padding_x = 6.0
        tag_margin = 6.0

        reserved_right = 0.0
        if pinned:
            reserved_right = max(
                reserved_right,
                float(tag_metrics.horizontalAdvance("PIN"))
                + tag_padding_x * 2
                + tag_margin,
            )
        if badge:
            reserved_right = max(
                reserved_right,
                float(tag_metrics.horizontalAdvance(badge))
                + tag_padding_x * 2
                + tag_margin,
            )

        text_rect = QRectF(
            text_left,
            content_rect.top(),
            max(1.0, content_rect.right() - text_left - reserved_right),
            content_rect.height(),
        )

        subtitle_font = QFont(style_option.font)
        subtitle_font.setPointSize(max(9, subtitle_font.pointSize()))
        subtitle_metrics = QFontMetrics(subtitle_font)
        max_lines = 4 if view_mode == "cards" else 3
        subtitle_height = min(
            text_rect.height(),
            float(subtitle_metrics.lineSpacing()) * float(max_lines),
        )
        subtitle_rect = QRectF(
            text_rect.left(),
            text_rect.top() + 2.0,
            text_rect.width(),
            subtitle_height,
        )

        painter.setFont(subtitle_font)
        painter.setPen(self._subtitle_color)
        painter.drawText(
            subtitle_rect,
            int(
                Qt.AlignmentFlag.AlignLeft
                | Qt.AlignmentFlag.AlignTop
                | Qt.TextFlag.TextWordWrap
            ),
            subtitle,
        )

        def draw_tag(text: str, right: float, top: float, bg: QColor) -> float:
            if not text:
                return right
            padding_x = tag_padding_x
            padding_y = 2.0
            width = tag_metrics.horizontalAdvance(text) + int(padding_x * 2)
            height = tag_metrics.height() + int(padding_y * 2)
            tag_rect = QRectF(
                right - width,
                top,
                width,
                height,
            )
            painter.setPen(Qt.PenStyle.NoPen)
            painter.setBrush(bg)
            painter.drawRoundedRect(tag_rect, 6.0, 6.0)
            painter.setPen(self._badge_fg)
            painter.setFont(tag_font)
            painter.drawText(
                tag_rect,
                int(Qt.AlignmentFlag.AlignCenter),
                text,
            )
            return tag_rect.left() - tag_margin

        tag_right = content_rect.right()
        tag_top = content_rect.top()
        if pinned:
            pin_bg = QColor(self._selection_color)
            pin_bg.setAlpha(60)
            tag_right = draw_tag("PIN", tag_right, tag_top, pin_bg)
        badge_height = float(tag_metrics.height() + 4.0)
        if view_mode == "list":
            badge_top = subtitle_rect.bottom() - badge_height
        else:
            badge_top = content_rect.bottom() - 2.0 - badge_height

        draw_tag(badge, content_rect.right(), badge_top, self._badge_bg)

        painter.restore()
