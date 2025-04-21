from PyQt6.QtCore import Qt, QMimeData
from PyQt6.QtGui import QDrag
from PyQt6.QtWidgets import QListWidget


class DraggableListWidget(QListWidget):
    def __init__(self, parent=None):
        super().__init__(parent)
        self.setDragEnabled(True)
        self.setAcceptDrops(True)
        self.setDragDropMode(QListWidget.DragDropMode.DragDrop)

    def startDrag(self, supportedActions):
        print("开始拖拽")
        item = self.currentItem()
        if item:
            mimeData = QMimeData()
            mimeData.setText(item.text())
            item_id = str(item.data(Qt.ItemDataRole.UserRole))
            mimeData.setData('application/x-item-id', item_id.encode())
            print(f"设置的 MIME 类型: {mimeData.formats()}")
            drag = QDrag(self)
            drag.setMimeData(mimeData)
            drag.exec(Qt.DropAction.CopyAction)
