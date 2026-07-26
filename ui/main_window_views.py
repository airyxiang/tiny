import logging
import os

from PyQt6.QtCore import Qt, QSize, QFileInfo, QSignalBlocker, QTimer, QUrl
from PyQt6.QtGui import QBrush, QColor, QIcon, QPixmap
from PyQt6.QtWidgets import QFileIconProvider, QListView, QListWidgetItem

from core.clipboard.image_payload import decode_image_payload_to_pixmap
from .list_widgets import ROLE_BADGE, ROLE_PINNED, ROLE_SUBTITLE, ROLE_VIEW_MODE

logger = logging.getLogger(__name__)


def _extract_local_paths(text: str) -> list[str]:
    paths: list[str] = []
    for raw in text.splitlines():
        candidate = raw.strip().replace("\x00", "")
        if not candidate:
            continue

        if candidate.startswith("file:"):
            url = QUrl(candidate)
            if url.isLocalFile():
                local_path = url.toLocalFile()
                if local_path:
                    paths.append(local_path)
            continue

        expanded = os.path.expanduser(candidate)
        if os.path.isabs(expanded):
            paths.append(expanded)
    return paths


def _truncate_preview(text: str, max_chars: int = 220) -> str:
    clean = text.strip()
    if len(clean) <= max_chars:
        return clean
    return clean[: max_chars - 1].rstrip() + "…"


def _truncate_multiline_preview(
    text: str,
    *,
    max_chars: int = 220,
    max_lines: int = 4,
) -> str:
    clean = text.strip()
    if not clean:
        return ""

    lines: list[str] = []
    for line in clean.splitlines():
        candidate = line.rstrip()
        if not candidate.strip():
            continue
        lines.append(candidate)
        if len(lines) >= max_lines:
            break

    if not lines:
        lines = [clean]
    return _truncate_preview("\n".join(lines), max_chars=max_chars)


class MainWindowViewsMixin:
    def _on_view_toggle(self, checked: bool) -> None:
        self._clipboard_view_mode = "list" if checked else "cards"
        self._apply_clipboard_view_mode()
        self.refresh_views()

    def _apply_clipboard_view_mode(self) -> None:
        if not hasattr(self, "list_widget") or self.list_widget is None:
            return

        if self._minimal_mode:
            self.list_widget.setViewMode(QListView.ViewMode.ListMode)
            self.list_widget.setUniformItemSizes(False)
            self.list_widget.setFlow(self.list_widget.Flow.TopToBottom)
            self.list_widget.setWrapping(False)
            self.list_widget.set_auto_column_counts(None)
            self.list_widget.set_max_item_width(None)
            self.list_widget.set_column_count(1)
            self.list_widget.set_layout_padding(12)
            self.list_widget.setSpacing(4)
            self.view_toggle_button.blockSignals(True)
            self.view_toggle_button.setChecked(True)
            self.view_toggle_button.blockSignals(False)
            self.view_toggle_button.setText("堆栈")
            return

        if self._clipboard_view_mode == "list":
            self.list_widget.setViewMode(QListView.ViewMode.ListMode)
            self.list_widget.setUniformItemSizes(False)
            self.list_widget.setFlow(self.list_widget.Flow.TopToBottom)
            self.list_widget.setWrapping(False)
            self.list_widget.set_auto_column_counts(None)
            self.list_widget.set_max_item_width(None)
            self.list_widget.set_column_count(1)
            self.list_widget.set_layout_padding(14)
            self.list_widget.setSpacing(6)

            icon = QIcon.fromTheme("view-list")
            self.view_toggle_button.setIcon(icon if not icon.isNull() else QIcon())
            self.view_toggle_button.setText("列表")
        else:
            self.list_widget.setViewMode(QListView.ViewMode.IconMode)
            self.list_widget.setUniformItemSizes(True)
            self.list_widget.setFlow(self.list_widget.Flow.LeftToRight)
            self.list_widget.setWrapping(True)
            self.list_widget.setSpacing(10)
            self.list_widget.set_layout_padding(24)
            self.list_widget.set_max_item_width(None)
            self.list_widget.set_column_count(4)
            self.list_widget.set_auto_column_counts(
                [4, 3, 2, 1],
                min_item_width=180,
            )

            icon = QIcon.fromTheme("view-grid")
            self.view_toggle_button.setIcon(icon if not icon.isNull() else QIcon())
            self.view_toggle_button.setText("卡片")

    def _get_item_base_color(self, content_type: str) -> QColor:
        color_alpha = 210
        palette = {
            "text": QColor("#E8F0FE"),
            "image": QColor("#E6F4EA"),
            "url": QColor("#F3E8FD"),
            "file-promise": QColor("#FEF3E2"),
            "binary": QColor("#ECEFF1"),
        }
        color = palette.get(content_type, QColor("#ECEFF1"))
        color.setAlpha(color_alpha)
        return color

    def _blend_colors(self, base: QColor, overlay: QColor, ratio: float) -> QColor:
        clamped_ratio = max(0.0, min(1.0, ratio))
        inv_ratio = 1.0 - clamped_ratio
        blended = QColor(
            int(base.red() * inv_ratio + overlay.red() * clamped_ratio),
            int(base.green() * inv_ratio + overlay.green() * clamped_ratio),
            int(base.blue() * inv_ratio + overlay.blue() * clamped_ratio),
        )
        blended.setAlpha(base.alpha())
        return blended

    def _get_item_background_brush(self, item) -> QBrush:
        color = self._get_item_base_color(item.content_type)
        if item.pinned:
            pinned_tint = QColor("#FFF2CC")
            pinned_tint.setAlpha(color.alpha())
            color = self._blend_colors(color, pinned_tint, 0.25)
        return QBrush(color)

    def _on_filter_all_toggled(self, checked: bool) -> None:
        if not checked:
            if not any(cb.isChecked() for cb in self._type_filter_checkboxes):
                blocker = QSignalBlocker(self.filter_all_checkbox)
                self.filter_all_checkbox.setChecked(True)
                del blocker
            return

        for checkbox in self._type_filter_checkboxes:
            blocker = QSignalBlocker(checkbox)
            checkbox.setChecked(False)
            del blocker
        self.refresh_views()

    def _on_filter_specific_toggled(self, _checked: bool) -> None:
        if any(cb.isChecked() for cb in self._type_filter_checkboxes):
            blocker = QSignalBlocker(self.filter_all_checkbox)
            self.filter_all_checkbox.setChecked(False)
            del blocker
        else:
            blocker = QSignalBlocker(self.filter_all_checkbox)
            self.filter_all_checkbox.setChecked(True)
            del blocker

        self.refresh_views()

    def _filter_clipboard_items_by_type(self, items):
        if self.filter_all_checkbox.isChecked():
            return items

        allowed_types = set()
        if self.filter_image_checkbox.isChecked():
            allowed_types.add("image")
        if self.filter_text_checkbox.isChecked():
            allowed_types.add("text")
        if self.filter_object_checkbox.isChecked():
            allowed_types.update({"file-promise", "binary"})
        if self.filter_link_checkbox.isChecked():
            allowed_types.add("url")

        return [item for item in items if item.content_type in allowed_types]

    def update_list(self, items=None):
        self.list_widget.clear()
        clipboard_items = items if items is not None else self.clipboard_manager.items
        clipboard_items = [
            item
            for item in clipboard_items
            if not self.clipboard_manager.is_panel_hidden(item)
        ]
        logger.debug(
            "update_list: rendering %d items",
            len(clipboard_items),
        )
        if not clipboard_items:
            self._add_empty_state_item()
            return
        icon_provider = QFileIconProvider()
        preview_max_chars = 300 if self._clipboard_view_mode == "cards" else 900
        preview_max_lines = 4 if self._clipboard_view_mode == "cards" else 3
        for item in clipboard_items:
            list_item = QListWidgetItem()
            subtitle = ""
            badge = item.content_type.upper()
            icon = QIcon()

            if item.content_type == "text":
                content = item.content or ""
                subtitle = _truncate_multiline_preview(
                    content,
                    max_chars=preview_max_chars,
                    max_lines=preview_max_lines,
                )
                badge = "TEXT"
                icon = QIcon.fromTheme("text-plain")
            elif item.content_type == "image":
                badge = "IMG"
                try:
                    payload = self.clipboard_manager.get_image_payload(item.id)
                    pixmap = decode_image_payload_to_pixmap(payload or "")
                    if pixmap is not None and not pixmap.isNull():
                        icon_pixmap = pixmap.scaled(
                            QSize(48, 48),
                            Qt.AspectRatioMode.KeepAspectRatio,
                            Qt.TransformationMode.SmoothTransformation,
                        )
                        icon = QIcon(icon_pixmap)
                    if icon.isNull():
                        icon = QIcon.fromTheme("image-x-generic")
                except Exception:
                    logger.exception("Failed to render image list item")
                    icon = QIcon.fromTheme("image-x-generic")
                subtitle = "Image"
            elif item.content_type == "url":
                badge = "URL"
                icon = QIcon.fromTheme("text-html")
                content = (item.content or "").strip()
                paths = _extract_local_paths(content)
                if paths:
                    subtitle = _truncate_multiline_preview(
                        "\n".join(paths),
                        max_chars=preview_max_chars,
                        max_lines=preview_max_lines,
                    )
                    icon = icon_provider.icon(QFileInfo(paths[0]))
                else:
                    subtitle = _truncate_multiline_preview(
                        content,
                        max_chars=preview_max_chars,
                        max_lines=preview_max_lines,
                    )
            elif item.content_type == "file-promise":
                badge = "FILE"
                content = (item.content or "").strip()
                paths = _extract_local_paths(content)
                if paths:
                    icon = icon_provider.icon(QFileInfo(paths[0]))
                    subtitle = _truncate_multiline_preview(
                        "\n".join(paths),
                        max_chars=preview_max_chars,
                        max_lines=preview_max_lines,
                    )
                else:
                    icon = QIcon.fromTheme("text-x-generic")
                    subtitle = _truncate_multiline_preview(
                        content,
                        max_chars=preview_max_chars,
                        max_lines=preview_max_lines,
                    )
            elif item.content_type == "binary":
                badge = "BIN"
                icon = QIcon.fromTheme("application-octet-stream")
                subtitle = "Binary data"
            else:
                icon = QIcon.fromTheme("text-x-generic")
                subtitle = _truncate_multiline_preview(
                    item.content or f"[{item.content_type}]",
                    max_chars=preview_max_chars,
                    max_lines=preview_max_lines,
                )

            list_item.setBackground(self._get_item_background_brush(item))
            list_item.setText("")
            if not icon.isNull():
                list_item.setIcon(icon)

            list_item.setData(ROLE_SUBTITLE, subtitle)
            list_item.setData(ROLE_BADGE, badge)
            list_item.setData(ROLE_PINNED, 1 if item.pinned else 0)
            list_item.setData(ROLE_VIEW_MODE, self._clipboard_view_mode)
            base_width = 320 if self._clipboard_view_mode == "list" else 220
            list_item.setSizeHint(QSize(base_width, 96))

            list_item.setData(Qt.ItemDataRole.UserRole, item.id)
            self.list_widget.addItem(list_item)

    def _add_empty_state_item(self) -> None:
        """Render a friendly placeholder when the list has nothing to show.

        Distinguishes "no history yet" from "search returned nothing". The row is
        non-selectable and carries no item id, so keyboard quick-select, Enter and
        the context menu all treat it as inert.
        """
        active_search = ""
        try:
            if self._minimal_mode and self.minimal_search_input is not None:
                active_search = self.minimal_search_input.text().strip()
            elif self.search_input is not None:
                active_search = self.search_input.text().strip()
        except Exception:
            active_search = ""

        message = (
            "未找到匹配项，试试其它关键词"
            if active_search
            else "暂无剪贴板记录，复制内容后会自动出现在这里"
        )

        placeholder = QListWidgetItem()
        placeholder.setData(ROLE_SUBTITLE, message)
        placeholder.setData(ROLE_BADGE, "")
        placeholder.setData(ROLE_PINNED, 0)
        placeholder.setData(ROLE_VIEW_MODE, self._clipboard_view_mode)
        placeholder.setData(Qt.ItemDataRole.UserRole, None)
        # Light translucent card so the dark delegate text stays legible.
        placeholder.setBackground(QBrush(QColor(236, 239, 241, 150)))
        placeholder.setFlags(Qt.ItemFlag.NoItemFlags)
        base_width = 320 if self._clipboard_view_mode == "list" else 220
        placeholder.setSizeHint(QSize(base_width, 72))
        self.list_widget.addItem(placeholder)

    def _maybe_load_more_history(self, value: int) -> None:
        """Pull in older history when the user scrolls near the bottom.

        The actual load is deferred to the event loop (never run synchronously
        from inside ``update_list``, which would re-enter the list rebuild and
        crash Qt). Only active when no search filter is narrowing the list.
        """
        if self._loading_more or self.list_widget is None:
            return

        scroll_bar = self.list_widget.verticalScrollBar()
        # Require a genuinely scrollable, scrolled-to-bottom list. This also
        # avoids spurious triggers while the list is first being populated.
        if scroll_bar.maximum() <= 0 or value < scroll_bar.maximum() - 48:
            return

        active_search = (
            self.minimal_search_input.text().strip()
            if self._minimal_mode
            else self.search_input.text().strip()
        )
        if active_search:
            return
        if not self.clipboard_manager.has_more_items():
            return

        self._loading_more = True
        QTimer.singleShot(0, lambda v=value: self._load_more_history(v))

    def _load_more_history(self, value: int) -> None:
        try:
            added = self.clipboard_manager.load_more()
            if added:
                self.refresh_views()
                self.list_widget.verticalScrollBar().setValue(value)
        finally:
            self._loading_more = False

    def search_items(self):
        self.refresh_views()

    def refresh_views(self):
        if self._minimal_mode:
            query = self.minimal_search_input.text().strip().lower()
            if not query:
                self.update_list(self.clipboard_manager.items)
                return
            filtered_clipboard = [
                item
                for item in self.clipboard_manager.items
                if self._match_item_query(item, query)
            ]
            self.update_list(filtered_clipboard)
            return

        query = self.search_input.text().strip().lower()
        if not query:
            self.update_list(
                self._filter_clipboard_items_by_type(self.clipboard_manager.items)
            )
            self.update_favorites()
            return

        filtered_clipboard = [
            item
            for item in self.clipboard_manager.items
            if self._match_item_query(item, query)
        ]
        filtered_clipboard = self._filter_clipboard_items_by_type(filtered_clipboard)
        filtered_favorites = [
            item
            for item in self.clipboard_manager.favorite_items
            if self._match_favorite_query(item, query)
        ]
        self.update_list(filtered_clipboard)
        self.update_favorites(filtered_favorites)

    def _match_item_query(self, item, query):
        if item.content_type in {"text", "url", "file-promise"}:
            if query in item.content.lower():
                return True
        if item.tags and query in str(item.tags).lower():
            return True
        return query in item.content_type.lower()

    def _match_favorite_query(self, item, query):
        if item.tags and query in str(item.tags).lower():
            return True
        if item.content_type in {"text", "url", "file-promise"}:
            return query in item.content.lower()
        return False
