from PyQt6.QtCore import Qt
from PyQt6.QtWidgets import QListWidget, QInputDialog, QMenu, QMessageBox
from PyQt6.QtGui import QGuiApplication
from .styles import DIALOG_STYLE  # 添加这行导入


class FavoritesList(QListWidget):
    def __init__(self, clipboard_manager, parent=None):
        super().__init__(parent)
        self.clipboard_manager = clipboard_manager
        self.setAcceptDrops(True)
        self.setDragDropMode(QListWidget.DragDropMode.DropOnly)
        
        # 启用右键菜单
        self.setContextMenuPolicy(Qt.ContextMenuPolicy.CustomContextMenu)
        self.customContextMenuRequested.connect(self.show_context_menu)
        
        # 设置自动换行和流式布局
        self.setFlow(QListWidget.Flow.LeftToRight)
        self.setResizeMode(QListWidget.ResizeMode.Adjust)
        self.setWrapping(True)
        self.setSpacing(2)
        self.setUniformItemSizes(False)
        
        # 设置视口属性以支持动态大小
        self.setViewMode(QListWidget.ViewMode.IconMode)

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
            dialog.setStyleSheet(DIALOG_STYLE)

            # dialog.setAttribute(Qt.WidgetAttribute.WA_TranslucentBackground)  # 设置窗口背景透明

            # 显示对话框并获取结果
            if dialog.exec() == QInputDialog.DialogCode.Accepted:
                tag = dialog.textValue()
                if tag and len(tag) <= 20:
                    self.clipboard_manager.add_favorite(item_id, tag)
                    # 添加成功后刷新显示
                    self.window().update_favorites()
                else:
                    QMessageBox.warning(self, '错误', '标签长度应在1到20个字符之间。')
            event.acceptProposedAction()
        else:
            event.ignore()

    # def mouseMoveEvent(self, event):
    #     if event.buttons() == Qt.MouseButton.LeftButton:
    #         # 获取当前选中的项目
    #         current_item = self.currentItem()
    #         if current_item:
    #             # 开始拖拽
    #             super().mouseMoveEvent(event)
    #     else:
    #         super().mouseMoveEvent(event)

    # def mouseReleaseEvent(self, event):
    #     # 检查鼠标释放位置是否在列表区域外
    #     if not self.rect().contains(event.pos()):
    #         current_item = self.currentItem()
    #         if current_item:
    #             # 获取项目的文本（标签）
    #             tag = current_item.text()
    #             # 从收藏夹中移除
    #             self.clipboard_manager.remove_favorite_by_tag(tag)
    #             # 更新显示
    #             self.window().update_favorites()
    #     super().mouseReleaseEvent(event)

    def mouseDoubleClickEvent(self, event):
        """处理双击事件"""
        current_item = self.currentItem()
        if current_item:
            # 获取项目ID
            item_id = current_item.data(Qt.ItemDataRole.UserRole)
            if item_id:
                # 从剪贴板管理器中获取内容
                for item in self.clipboard_manager.items:
                    if item.id == item_id:
                        # 复制到剪贴板
                        clipboard = QGuiApplication.clipboard()
                        clipboard.setText(item.content)
                        
                        # 显示提示消息
                        # QMessageBox.information(
                        #     self,
                        #     "复制成功",
                        #     f"已将收藏内容复制到剪贴板",
                        #     QMessageBox.StandardButton.Ok
                        # )
                        break
        super().mouseDoubleClickEvent(event)

    def show_context_menu(self, position):
        """显示右键菜单"""
        current_item = self.currentItem()
        if current_item:
            menu = QMenu(self)
            
            # 添加菜单项
            edit_action = menu.addAction("修改标签")
            remove_action = menu.addAction("取消收藏")
            
            # 显示菜单并获取选择的动作
            action = menu.exec(self.mapToGlobal(position))
            # 获取项目ID
            item_id = current_item.data(Qt.ItemDataRole.UserRole)

            if action == remove_action:
                # item_id = current_item.data(Qt.ItemDataRole.UserRole)
                # 移除标签
                self.clipboard_manager.remove_tag(item_id)
                # 从收藏列表中移除
                self.takeItem(self.row(current_item))
                # 刷新显示
                self.window().update_favorites()
            
            elif action == edit_action:
                # 修改标签
                tag = current_item.text()
                print(f'tag is {tag}')
                dialog = QInputDialog(self)
                dialog.setWindowFlags(Qt.WindowType.Dialog | Qt.WindowType.CustomizeWindowHint)
                dialog.setLabelText('请输入新的标签（最多20字符）：')
                dialog.setTextValue(tag)
                dialog.setWindowTitle('修改收藏标签')
                dialog.setStyleSheet(DIALOG_STYLE)  # 添加这行应用样式

                if dialog.exec() == QInputDialog.DialogCode.Accepted:
                    new_tag = dialog.textValue()
                    if new_tag and len(new_tag) <= 20 and new_tag != tag:
                        self.clipboard_manager.update_favorite_tag(item_id, new_tag)
                        self.window().update_favorites()
