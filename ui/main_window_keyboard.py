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
                    shift = bool(
                        event.modifiers() & Qt.KeyboardModifier.ShiftModifier
                    )
                    if (
                        shift
                        and self.clipboard_manager.shift_enter_plain
                        and self._handle_plain_enter(current_item)
                    ):
                        return True
                    if self.clipboard_manager.paste_on_enter:
                        self.paste_from_clipboard_items(current_item)
                    else:
                        self.copy_from_clipboard_items_quick(current_item)
                return True
        return QMainWindow.eventFilter(self, obj, event)

    def _handle_plain_enter(self, current_item) -> bool:
        """Shift+Enter: act on the item as plain text. Returns False to fall back.

        Only textual items support plain-text handling; for others (images) we
        defer to the normal Enter behaviour.
        """
        clip_item = self._find_item_by_id(
            current_item.data(Qt.ItemDataRole.UserRole)
        )
        if clip_item is None or clip_item.content_type not in self._TEXTUAL_TYPES:
            return False
        if self.clipboard_manager.paste_on_enter:
            self.paste_item_as_plain_text(clip_item)
        else:
            self.copy_item_as_plain_text(clip_item)
        return True
