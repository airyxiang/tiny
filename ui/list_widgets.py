from PyQt6.QtCore import Qt, QMimeData, QSize
from PyQt6.QtGui import QDrag
from PyQt6.QtWidgets import QListWidget


class DraggableListWidget(QListWidget):
    COLUMN_COUNT = 3
    LAYOUT_PADDING = 30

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

    def startDrag(self, supportedActions):
        item = self.currentItem()
        if item:
            mimeData = QMimeData()
            mimeData.setText(item.text())
            item_id = str(item.data(Qt.ItemDataRole.UserRole))
            mimeData.setData('application/x-item-id', item_id.encode())
            drag = QDrag(self)
            drag.setMimeData(mimeData)
            drag.exec(Qt.DropAction.CopyAction)

    def resizeEvent(self, event):
        super().resizeEvent(event)
        self._apply_three_column_layout()

    def _on_model_changed(self, *_args):
        self._apply_three_column_layout()

    def _apply_three_column_layout(self) -> None:
        viewport_width = self.viewport().width()
        if viewport_width <= 0 or self.COLUMN_COUNT <= 0:
            return

        spacing = self.spacing()
        available_width = max(1, viewport_width - self.LAYOUT_PADDING)
        available_width -= spacing * (self.COLUMN_COUNT - 1)
        item_width = max(1, available_width // self.COLUMN_COUNT)
        self._last_item_width = item_width

        for row in range(self.count()):
            item = self.item(row)
            if item is None:
                continue

            size_hint = item.sizeHint()
            if size_hint.width() == item_width and size_hint.height() > 0:
                continue

            item_height = size_hint.height()
            if item_height <= 0:
                item_height = self.sizeHintForRow(row)
            if item_height <= 0:
                item_height = max(self.fontMetrics().height(), self.iconSize().height()) + 20

            item.setSizeHint(QSize(item_width, item_height))
