import logging

from PyQt6.QtGui import QKeySequence, QShortcut
from PyQt6.QtWidgets import (
    QCheckBox,
    QComboBox,
    QDialog,
    QDialogButtonBox,
    QFormLayout,
    QHBoxLayout,
    QLabel,
    QLineEdit,
    QMessageBox,
    QPlainTextEdit,
    QPushButton,
    QSpinBox,
    QWidget,
)

from configuration.hotkey import SHOW
from core.hotkey import GlobalHotkey

from .styles import DIALOG_STYLE

logger = logging.getLogger(__name__)


def _build_sensitive_keywords_editor(
    keywords: list[str],
) -> tuple[QWidget, QPlainTextEdit]:
    """Build a collapsed editor that does not reveal keywords by default."""
    editor = QPlainTextEdit()
    editor.setPlaceholderText("每行一个关键词（不区分大小写）")
    editor.setFixedHeight(96)
    editor.setPlainText("\n".join(keywords))
    editor.setVisible(False)

    header = QWidget()
    header_layout = QHBoxLayout(header)
    header_layout.setContentsMargins(0, 0, 0, 0)

    count = len(keywords)
    summary = QLabel("未配置" if count == 0 else f"已配置 {count} 个")
    toggle = QPushButton("编辑")
    toggle.setCheckable(True)

    def set_editor_visible(checked: bool) -> None:
        editor.setVisible(checked)
        toggle.setText("收起" if checked else "编辑")
        if checked:
            editor.setFocus()

    toggle.toggled.connect(set_editor_visible)
    header_layout.addWidget(summary)
    header_layout.addStretch()
    header_layout.addWidget(toggle)
    return header, editor


class MainWindowSettingsMixin:
    def open_settings(self) -> None:
        dialog = QDialog(self)
        dialog.setWindowTitle("设置")
        dialog.setMinimumWidth(360)
        dialog.setStyleSheet(DIALOG_STYLE)
        QShortcut(QKeySequence.StandardKey.Close, dialog, dialog.reject)

        layout = QFormLayout(dialog)
        settings = self.clipboard_manager.settings_service

        hotkey_input = QLineEdit()
        hotkey_input.setPlaceholderText("例如：ctrl+alt+cmd+i")

        stored_hotkey = settings.show_hotkey
        if stored_hotkey:
            hotkey_input.setText(stored_hotkey)
        else:
            hotkey_input.setText(SHOW)

        max_items_input = QSpinBox()
        max_items_input.setRange(10, 1000)
        max_items_input.setValue(self.clipboard_manager.max_items)

        stored_max_items = settings.max_items
        if stored_max_items is not None:
            max_items_input.setValue(stored_max_items)

        layout.addRow("唤起快捷键:", hotkey_input)
        layout.addRow("最大记录数:", max_items_input)

        (
            sensitive_keywords_header,
            sensitive_keywords_input,
        ) = _build_sensitive_keywords_editor(
            self.clipboard_manager.sensitive_keywords
        )

        sensitive_panel_hidden_input = QCheckBox("命中后从候选区隐藏")
        sensitive_panel_hidden_input.setChecked(
            self.clipboard_manager.sensitive_panel_hidden
        )

        sensitive_indicator_enabled_input = QCheckBox("命中后显示悬浮提醒")
        sensitive_indicator_enabled_input.setChecked(
            self.clipboard_manager.sensitive_indicator_enabled
        )

        sensitive_corner_input = QComboBox()
        sensitive_corner_input.addItem("右下", "bottom-right")
        sensitive_corner_input.addItem("右上", "top-right")
        sensitive_corner_input.addItem("左下", "bottom-left")
        sensitive_corner_input.addItem("左上", "top-left")
        current_corner = self.clipboard_manager.sensitive_indicator_corner
        for i in range(sensitive_corner_input.count()):
            if sensitive_corner_input.itemData(i) == current_corner:
                sensitive_corner_input.setCurrentIndex(i)
                break

        layout.addRow("敏感词:", sensitive_keywords_header)
        layout.addRow("", sensitive_keywords_input)
        layout.addRow("", sensitive_panel_hidden_input)
        layout.addRow("", sensitive_indicator_enabled_input)
        layout.addRow("悬浮位置:", sensitive_corner_input)

        paste_on_enter_input = QCheckBox("按 Enter 直接粘贴到上一个应用（关闭则仅复制到剪贴板）")
        paste_on_enter_input.setChecked(self.clipboard_manager.paste_on_enter)
        layout.addRow("回车行为:", paste_on_enter_input)

        shift_enter_plain_input = QCheckBox("按 Shift+Enter 以纯文本（无格式）粘贴/复制")
        shift_enter_plain_input.setChecked(self.clipboard_manager.shift_enter_plain)
        layout.addRow("", shift_enter_plain_input)

        feature_calc_input = QCheckBox("计算器 / 转换工具")
        feature_calc_input.setChecked(
            self.clipboard_manager.is_feature_enabled("calculator")
        )
        feature_mfa_input = QCheckBox("MFA 验证码")
        feature_mfa_input.setChecked(self.clipboard_manager.is_feature_enabled("mfa"))
        feature_fav_input = QCheckBox("收藏夹")
        feature_fav_input.setChecked(
            self.clipboard_manager.is_feature_enabled("favorites")
        )
        layout.addRow("启用模块:", feature_calc_input)
        layout.addRow("", feature_mfa_input)
        layout.addRow("", feature_fav_input)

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

        new_keywords = [
            line.strip()
            for line in sensitive_keywords_input.toPlainText().splitlines()
            if line.strip()
        ]
        new_panel_hidden = sensitive_panel_hidden_input.isChecked()
        new_indicator_enabled = sensitive_indicator_enabled_input.isChecked()
        new_corner = sensitive_corner_input.currentData() or "bottom-right"

        sensitive_changed = (
            new_keywords != self.clipboard_manager.sensitive_keywords
            or new_panel_hidden != self.clipboard_manager.sensitive_panel_hidden
            or new_indicator_enabled != self.clipboard_manager.sensitive_indicator_enabled
            or new_corner != self.clipboard_manager.sensitive_indicator_corner
        )
        if sensitive_changed:
            self.clipboard_manager.save_sensitive_settings(
                keywords=new_keywords,
                panel_hidden=new_panel_hidden,
                indicator_enabled=new_indicator_enabled,
                indicator_corner=new_corner,
            )
            self.refresh_views()
            self._refresh_detail_visibility()

        max_items_saved = False
        if stored_max_items is None or new_max_items != stored_max_items:
            self.clipboard_manager.set_max_items(new_max_items)
            settings.max_items = new_max_items
            max_items_saved = True

        if stored_hotkey is None:
            stored_hotkey = SHOW

        hotkey_saved = False
        hotkey_failed = False
        if new_hotkey != stored_hotkey:
            hotkey_updated = self._apply_global_hotkey(new_hotkey)
            if hotkey_updated:
                settings.show_hotkey = new_hotkey
                hotkey_saved = True
            else:
                hotkey_failed = True

        new_paste_on_enter = paste_on_enter_input.isChecked()
        paste_on_enter_changed = (
            new_paste_on_enter != self.clipboard_manager.paste_on_enter
        )
        if paste_on_enter_changed:
            self.clipboard_manager.set_paste_on_enter(new_paste_on_enter)

        new_shift_enter_plain = shift_enter_plain_input.isChecked()
        shift_enter_plain_changed = (
            new_shift_enter_plain != self.clipboard_manager.shift_enter_plain
        )
        if shift_enter_plain_changed:
            self.clipboard_manager.set_shift_enter_plain(new_shift_enter_plain)

        features_changed = False
        for name, widget in (
            ("calculator", feature_calc_input),
            ("mfa", feature_mfa_input),
            ("favorites", feature_fav_input),
        ):
            new_value = widget.isChecked()
            if new_value != self.clipboard_manager.is_feature_enabled(name):
                self.clipboard_manager.set_feature_enabled(name, new_value)
                features_changed = True
        if features_changed:
            self._apply_feature_visibility()

        if (
            not max_items_saved
            and not hotkey_saved
            and not sensitive_changed
            and not paste_on_enter_changed
            and not shift_enter_plain_changed
            and not features_changed
        ):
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

        normalized = result.normalized_shortcut or "未知"
        QMessageBox.warning(
            self,
            "全局热键注册失败",
            "无法注册全局热键，已恢复为原快捷键。\n\n"
            f"快捷键：{shortcut}\n"
            f"解析结果：{normalized}\n"
            f"错误信息：{result.error}\n\n"
            "在 macOS 上，请前往以下位置授予权限：\n"
            "系统设置 → 隐私与安全性 → 辅助功能，\n"
            "如仍无效，请同时开启“输入监控”。",
        )
        return False
