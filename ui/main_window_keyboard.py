from PyQt6.QtCore import QEvent, Qt
from PyQt6.QtWidgets import QMainWindow


class MainWindowKeyboardMixin:
    def eventFilter(self, obj, event):
        if obj == self.search_input and event.type() == QEvent.Type.KeyPress:
            if event.key() == Qt.Key.Key_Down:
                self.list_widget.setFocus()
                if self.list_widget.count() > 0:
                    self.list_widget.setCurrentRow(0)
                return True
            if event.key() == Qt.Key.Key_Up:
                self.list_widget.setFocus()
                if self.list_widget.count() > 0:
                    self.list_widget.setCurrentRow(self.list_widget.count() - 1)
                return True
        if obj == self.list_widget and event.type() == QEvent.Type.KeyPress:
            if event.key() == Qt.Key.Key_Return or event.key() == Qt.Key.Key_Enter:
                current_item = self.list_widget.currentItem()
                if current_item:
                    self.paste_from_clipboard_items(current_item)
                return True
        return QMainWindow.eventFilter(self, obj, event)
