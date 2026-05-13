from PyQt6.QtCore import Qt
from PyQt6.QtGui import QKeySequence, QShortcut
from PyQt6.QtWidgets import QListWidget, QInputDialog, QMenu, QMessageBox

from .styles import DIALOG_STYLE, RIGHT_BUTTON_MENU  # 添加这行导入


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
        if event.mimeData().hasFormat('application/x-item-id'):
            event.acceptProposedAction()
        else:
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
            dialog.setWindowFlags(
                Qt.WindowType.Dialog | Qt.WindowType.FramelessWindowHint | Qt.WindowType.CustomizeWindowHint)
            # 设置对话框属性
            dialog.setLabelText('请输入收藏标签（最多20字符）：')
            dialog.setTextValue('')
            dialog.setWindowTitle('添加收藏标签')
            dialog.setStyleSheet(DIALOG_STYLE)
            QShortcut(QKeySequence.StandardKey.Close, dialog, dialog.reject)

            # dialog.setAttribute(Qt.WidgetAttribute.WA_TranslucentBackground)  # 设置窗口背景透明

            # 显示对话框并获取结果
            if dialog.exec() == QInputDialog.DialogCode.Accepted:
                tag = dialog.textValue()
                if tag and len(tag) <= 20:
                    self.clipboard_manager.add_favorite(item_id, tag)
                    self.window().update_favorites()
                else:
                    alert = QMessageBox()
                    if not tag:
                        alert.warning(self, "错误", "输入不能为空")
                    elif len(tag) > 20:
                        alert.warning(self, '错误', '标签长度应在1到20个字符之间。')
            event.acceptProposedAction()
        else:
            event.ignore()

    def show_context_menu(self, position):
        """显示右键菜单"""
        current_item = self.currentItem()
        if current_item:
            menu = QMenu(self)
            menu.setStyleSheet(RIGHT_BUTTON_MENU)
            edit_action = menu.addAction("修改标签")
            remove_action = menu.addAction("取消收藏")
            action = menu.exec(self.mapToGlobal(position))
            item_id = current_item.data(Qt.ItemDataRole.UserRole)
            if action == remove_action:
                # item_id = current_item.data(Qt.ItemDataRole.UserRole)
                # 移除标签
                self.clipboard_manager.remove_favorite_by_id(item_id)
                # 从收藏列表中移除
                # self.takeItem(self.row(current_item))
                # 刷新显示
                self.window().update_favorites()

            elif action == edit_action:
                # 修改标签
                tag = current_item.text()
                dialog = QInputDialog(self)
                dialog.setWindowFlags(Qt.WindowType.Dialog | Qt.WindowType.CustomizeWindowHint)
                dialog.setLabelText('请输入新的标签（最多20字符）：')
                dialog.setTextValue(tag)
                dialog.setWindowTitle('修改收藏标签')
                dialog.setStyleSheet(DIALOG_STYLE)  # 添加这行应用样式
                QShortcut(QKeySequence.StandardKey.Close, dialog, dialog.reject)

                if dialog.exec() == QInputDialog.DialogCode.Accepted:
                    new_tag = dialog.textValue()
                    if new_tag and len(new_tag) <= 20 and new_tag != tag:
                        self.clipboard_manager.update_favorite_tag(item_id, new_tag)
                        self.window().update_favorites()
                    else:
                        alert = QMessageBox()
                        if not new_tag:
                            alert.warning(self, "错误", "输入不能为空")
                        elif len(new_tag) > 20:
                            alert.warning(self, '错误', '标签长度应在1到20个字符之间。')
