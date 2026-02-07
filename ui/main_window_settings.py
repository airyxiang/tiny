import logging

from PyQt6.QtWidgets import (
    QDialog,
    QDialogButtonBox,
    QFormLayout,
    QLineEdit,
    QMessageBox,
    QSpinBox,
)

from configuration.hotkey import SHOW
from core.hotkey import GlobalHotkey

from .styles import DIALOG_STYLE

logger = logging.getLogger(__name__)


class MainWindowSettingsMixin:
    def open_settings(self) -> None:
        dialog = QDialog(self)
        dialog.setWindowTitle("设置")
        dialog.setMinimumWidth(360)
        dialog.setStyleSheet(DIALOG_STYLE)

        layout = QFormLayout(dialog)

        hotkey_input = QLineEdit()
        hotkey_input.setPlaceholderText("例如：ctrl+alt+cmd+i")

        stored_hotkey = self.clipboard_manager.db.get_setting("show_hotkey")
        if stored_hotkey:
            hotkey_input.setText(stored_hotkey)
        else:
            hotkey_input.setText(SHOW)

        max_items_input = QSpinBox()
        max_items_input.setRange(10, 1000)
        max_items_input.setValue(self.clipboard_manager.max_items)

        stored_max_items = self.clipboard_manager.db.get_setting("max_items")
        if stored_max_items:
            max_items_input.setValue(int(stored_max_items))

        layout.addRow("唤起快捷键:", hotkey_input)
        layout.addRow("最大记录数:", max_items_input)

        button_box = QDialogButtonBox(
            QDialogButtonBox.StandardButton.Ok
            | QDialogButtonBox.StandardButton.Cancel
        )
        button_box.accepted.connect(dialog.accept)
        button_box.rejected.connect(dialog.reject)
        layout.addRow(button_box)

        def validate_and_accept() -> None:
            if not hotkey_input.text().strip():
                QMessageBox.warning(self, "错误", "快捷键不能为空")
                return
            dialog.accept()

        button_box.accepted.disconnect()
        button_box.accepted.connect(validate_and_accept)

        if dialog.exec() != QDialog.DialogCode.Accepted:
            return

        new_hotkey = hotkey_input.text().strip()
        new_max_items = max_items_input.value()

        max_items_saved = False
        if stored_max_items is None or new_max_items != int(stored_max_items):
            self.clipboard_manager.set_max_items(new_max_items)
            self.clipboard_manager.db.set_setting("max_items", str(new_max_items))
            max_items_saved = True

        if stored_hotkey is None:
            stored_hotkey = SHOW

        hotkey_saved = False
        hotkey_failed = False
        if new_hotkey != stored_hotkey:
            hotkey_updated = self._apply_global_hotkey(new_hotkey)
            if hotkey_updated:
                self.clipboard_manager.db.set_setting("show_hotkey", new_hotkey)
                hotkey_saved = True
            else:
                hotkey_failed = True

        if not max_items_saved and not hotkey_saved:
            return

        if hotkey_failed:
            QMessageBox.information(
                self,
                "成功",
                "最大记录数已保存；快捷键注册失败，已保持原快捷键",
            )
            return

        QMessageBox.information(self, "成功", "设置已保存")

    def _apply_global_hotkey(self, shortcut: str) -> bool:
        if self.global_hotkey is None:
            QMessageBox.warning(self, "错误", "快捷键尚未初始化")
            return False

        old_hotkey = self.global_hotkey
        old_hotkey.unregister()

        new_hotkey = GlobalHotkey(shortcut, self)
        new_hotkey.triggered.connect(self.toggle_visibility)
        result = new_hotkey.register()
        if result.success:
            self.global_hotkey = new_hotkey
            return True

        old_result = old_hotkey.register()
        if not old_result.success:
            logger.error(
                "Failed to re-register old global hotkey: %s",
                old_result.error,
            )
        self.global_hotkey = old_hotkey

        normalized = result.normalized_shortcut or "<unknown>"
        QMessageBox.warning(
            self,
            "Hotkey registration failed",
            "Global hotkey could not be registered.\n\n"
            f"Shortcut: {shortcut}\n"
            f"Normalized: {normalized}\n"
            f"Error: {result.error}\n\n"
            "On macOS, grant permissions in:\n"
            "System Settings → Privacy & Security → Accessibility\n"
            "and possibly Input Monitoring.",
        )
        return False
