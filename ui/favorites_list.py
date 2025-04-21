from PyQt6.QtCore import Qt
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
            
            # 创建对话框
            dialog = QInputDialog(self)
            # 设置窗口标志
            dialog.setWindowFlags(Qt.WindowType.Dialog | Qt.WindowType.FramelessWindowHint | Qt.WindowType.CustomizeWindowHint)
            # 设置对话框属性
            dialog.setLabelText('请输入收藏标签（最多20字符）：')
            dialog.setTextValue('')
            dialog.setWindowTitle('添加收藏标签')
            
            # # 设置不透明度
            # dialog.setAttribute(Qt.WidgetAttribute.WA_TranslucentBackground, False)
            # dialog.setWindowOpacity(1.0)
            
            # 显示对话框并获取结果
            if dialog.exec() == QInputDialog.DialogCode.Accepted:
                tag = dialog.textValue()
                if tag and len(tag) <= 20:
                    self.clipboard_manager.add_favorite(item_id, tag)
                    # 触发更新
                    self.window().update_favorites()
            event.acceptProposedAction()
        else:
            event.ignore()
