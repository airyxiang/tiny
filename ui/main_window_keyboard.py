from PyQt6.QtCore import QEvent, Qt
from PyQt6.QtWidgets import QMainWindow


class MainWindowKeyboardMixin:
    def eventFilter(self, obj, event):
        search_inputs = [self.search_input]
        if self.minimal_search_input is not None:
            search_inputs.append(self.minimal_search_input)

        if obj in search_inputs and event.type() == QEvent.Type.KeyPress:
            if event.key() == Qt.Key.Key_Down:
                if self.list_widget is None:
                    return True
                self.list_widget.setFocus()
                if self.list_widget.count() > 0:
                    self.list_widget.setCurrentRow(0)
                return True
            if event.key() == Qt.Key.Key_Up:
                if self.list_widget is None:
                    return True
                self.list_widget.setFocus()
                if self.list_widget.count() > 0:
                    self.list_widget.setCurrentRow(self.list_widget.count() - 1)
                return True
        if (
            self.list_widget is not None
            and obj == self.list_widget
            and event.type() == QEvent.Type.KeyPress
        ):
            if event.key() == Qt.Key.Key_Return or event.key() == Qt.Key.Key_Enter:
                current_item = self.list_widget.currentItem()
                if current_item:
                    if self.clipboard_manager.paste_on_enter:
                        self.paste_from_clipboard_items(current_item)
                    else:
                        self.copy_from_clipboard_items_quick(current_item)
                return True
        return QMainWindow.eventFilter(self, obj, event)
