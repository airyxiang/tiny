from PyQt6.QtWidgets import QListWidget, QInputDialog


class FavoritesList(QListWidget):
    def __init__(self, clipboard_manager, parent=None):
        super().__init__(parent)
        self.clipboard_manager = clipboard_manager
        self.setAcceptDrops(True)
        self.setDragDropMode(QListWidget.DragDropMode.DropOnly)

    def dragEnterEvent(self, event):
        print(f"MIME formats: {event.mimeData().formats()}")
        if event.mimeData().hasFormat('application/x-item-id'):
            print("Found correct MIME type")
            event.acceptProposedAction()
        else:
            print("Incorrect MIME type")
            event.ignore()

    def dragMoveEvent(self, event):
        if event.mimeData().hasFormat('application/x-item-id'):
            event.acceptProposedAction()
        else:
            event.ignore()

    def dragLeaveEvent(self, event):
        super().dragLeaveEvent(event)

    def dropEvent(self, event):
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
