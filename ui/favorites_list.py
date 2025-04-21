from PyQt6.QtWidgets import QListWidget, QInputDialog
from PyQt6.QtCore import Qt

class FavoritesList(QListWidget):
    def __init__(self, clipboard_manager, parent=None):
        super().__init__(parent)
        self.clipboard_manager = clipboard_manager
        self.setAcceptDrops(True)
        self.setDragDropMode(QListWidget.DragDropMode.DropOnly)

    def dragEnterEvent(self, event):
        print("进入拖拽区域")
        print(f"MIME formats: {event.mimeData().formats()}")
        if event.mimeData().hasFormat('application/x-item-id'):
            print("Found correct MIME type")
            event.acceptProposedAction()
        else:
            print("Incorrect MIME type")
            event.ignore()

    def dragMoveEvent(self, event):
        print("拖拽移动")
        if event.mimeData().hasFormat('application/x-item-id'):
            event.acceptProposedAction()
        else:
            event.ignore()

    def dragLeaveEvent(self, event):
        print("离开拖拽区域")
        super().dragLeaveEvent(event)

    def dropEvent(self, event):
        print("放下事件触发")
        if event.mimeData().hasFormat('application/x-item-id'):
            item_id = int(event.mimeData().data('application/x-item-id').data().decode())
            tag, ok = QInputDialog.getText(
                self,
                '添加收藏标签',
                '请输入收藏标签（最多20字符）：',
                text=''
            )
            if ok and tag and len(tag) <= 20:
                self.clipboard_manager.add_favorite(item_id, tag)
                # 触发更新
                self.window().update_favorites()
            event.acceptProposedAction()
        else:
            event.ignore()