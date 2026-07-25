from PyQt6.QtCore import QEvent, Qt
from PyQt6.QtWidgets import QMainWindow


class MainWindowKeyboardMixin:
    def _active_search_input(self):
        if self._minimal_mode and self.minimal_search_input is not None:
            return self.minimal_search_input
        return self.search_input

    def eventFilter(self, obj, event):
        search_inputs = [self.search_input]
        if self.minimal_search_input is not None:
            search_inputs.append(self.minimal_search_input)

        if obj in search_inputs and event.type() == QEvent.Type.KeyPress:
            if event.key() == Qt.Key.Key_Down:
                self._focus_candidates()
                return True
            if event.key() == Qt.Key.Key_Up:
                self._focus_favorites()
                return True
            if (
                self._minimal_mode
                and event.key() in (Qt.Key.Key_Return, Qt.Key.Key_Enter)
            ):
                self._activate_first_candidate(event)
                return True
            if event.key() == Qt.Key.Key_Escape:
                if self._minimal_mode:
                    self.hideToBackground()
                elif obj.text():
                    # In regular mode the first Esc clears a non-empty search;
                    # a second Esc hides the panel.
                    obj.clear()
                else:
                    self.hideToBackground()
                return True

        favorites_list = getattr(self, "favorites_list", None)
        is_list = self.list_widget is not None and obj == self.list_widget
        is_fav = favorites_list is not None and obj == favorites_list

        if (is_list or is_fav) and event.type() == QEvent.Type.KeyPress:
            if event.key() == Qt.Key.Key_Escape:
                self.hideToBackground()
                return True
            # Type-to-search: any printable character (incl. digits) typed while a
            # result list has focus is redirected into the search box.
            if self._forward_to_search(event):
                return True
            if event.key() in (Qt.Key.Key_Return, Qt.Key.Key_Enter):
                if is_list:
                    self._activate_current_clipboard_item(event)
                else:
                    self._activate_current_favorite_item(event)
                return True

        return QMainWindow.eventFilter(self, obj, event)

    def _forward_to_search(self, event) -> bool:
        """Redirect a printable keystroke to the active search box.

        Returns True when the event was consumed. Navigation/control keys (arrows,
        Enter, Backspace, Tab, Esc) produce no printable text and fall through.
        Keystrokes with Cmd/Ctrl/Alt held are left alone so shortcuts still work.
        """
        text = event.text()
        if not text or not text.isprintable():
            return False
        blocking = (
            Qt.KeyboardModifier.ControlModifier
            | Qt.KeyboardModifier.MetaModifier
            | Qt.KeyboardModifier.AltModifier
        )
        if event.modifiers() & blocking:
            return False
        search = self._active_search_input()
        if search is None:
            return False
        search.setFocus()
        search.insert(text)
        return True

    def _focus_candidates(self) -> None:
        if self.list_widget is None:
            return
        self.list_widget.setFocus()
        if self.list_widget.count() > 0:
            first = self.list_widget.item(0)
            # Skip the non-selectable empty-state placeholder (no item id).
            if first is not None and first.data(Qt.ItemDataRole.UserRole) is not None:
                self.list_widget.setCurrentRow(0)

    def _activate_first_candidate(self, event) -> None:
        """Activate the selected or first result directly from minimal search."""
        if self.list_widget is None or self.list_widget.count() == 0:
            return

        current_item = self.list_widget.currentItem()
        if (
            current_item is None
            or current_item.data(Qt.ItemDataRole.UserRole) is None
        ):
            current_item = self.list_widget.item(0)
            if (
                current_item is None
                or current_item.data(Qt.ItemDataRole.UserRole) is None
            ):
                return
            self.list_widget.setCurrentItem(current_item)

        self._activate_current_clipboard_item(event)

    def _focus_favorites(self) -> None:
        favorites_list = getattr(self, "favorites_list", None)
        if (
            favorites_list is None
            or self._minimal_mode
            or not favorites_list.isVisible()
            or favorites_list.count() == 0
        ):
            return
        favorites_list.setFocus()
        favorites_list.setCurrentRow(0)

    def _activate_current_clipboard_item(self, event) -> None:
        current_item = self.list_widget.currentItem()
        if current_item is None or current_item.data(Qt.ItemDataRole.UserRole) is None:
            return
        shift = bool(event.modifiers() & Qt.KeyboardModifier.ShiftModifier)
        if self._minimal_mode:
            if shift:
                self.copy_from_clipboard_items_quick(current_item)
            else:
                self.paste_from_clipboard_items(current_item)
            return
        if (
            shift
            and self.clipboard_manager.shift_enter_plain
            and self._handle_plain_enter(current_item)
        ):
            return
        if self.clipboard_manager.paste_on_enter:
            self.paste_from_clipboard_items(current_item)
        else:
            self.copy_from_clipboard_items_quick(current_item)

    def _activate_current_favorite_item(self, event) -> None:
        favorites_list = getattr(self, "favorites_list", None)
        if favorites_list is None:
            return
        current_item = favorites_list.currentItem()
        if current_item is None or current_item.data(Qt.ItemDataRole.UserRole) is None:
            return
        if self.clipboard_manager.paste_on_enter:
            self.paste_from_favorite(current_item)
        else:
            self.copy_from_favorite(current_item)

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
