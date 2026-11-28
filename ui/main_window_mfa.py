import time

from PyQt6.QtCore import QTimer, Qt, pyqtSignal
from PyQt6.QtWidgets import (
    QApplication,
    QDialog,
    QDialogButtonBox,
    QFormLayout,
    QFrame,
    QHBoxLayout,
    QLabel,
    QLineEdit,
    QMessageBox,
    QVBoxLayout,
    QWidget,
)

from .styles import CODE_DISPLAY, DIALOG_STYLE


class MFACodeDisplay(QLineEdit):
    clicked = pyqtSignal()

    def mousePressEvent(self, event):
        if event.button() == Qt.MouseButton.LeftButton:
            self.clicked.emit()
        event.accept()


class MainWindowMFAMixin:
    def update_mfa_codes(self):
        """更新 MFA 验证码显示"""
        codes = self.mfa_service.get_all_codes()
        self._mfa_last_slot = int(time.time() // 30)
        self._mfa_count = len(codes)
        self._mfa_codes_by_id = {code.id: code for code in codes}

        self.mfa_displays.clear()
        self._sync_mfa_title()

        previous_id = self.mfa_selector.currentData()
        self.mfa_selector.blockSignals(True)
        self.mfa_selector.clear()

        if not codes:
            self.mfa_selector.addItem("暂无 2FA 条目", None)
            self.mfa_selector.setEnabled(False)
            self.mfa_selector.hide()
            self.mfa_selector.blockSignals(False)
            self._render_empty_mfa_state()
            self._update_mfa_progress()
            return

        self.mfa_selector.setEnabled(True)
        self.mfa_selector.show()
        for code in codes:
            self.mfa_selector.addItem(self._format_mfa_selector_label(code), code.id)

        selected_index = 0
        if previous_id is not None:
            for index in range(self.mfa_selector.count()):
                if self.mfa_selector.itemData(index) == previous_id:
                    selected_index = index
                    break
        self.mfa_selector.setCurrentIndex(selected_index)
        self.mfa_selector.blockSignals(False)

        self._render_selected_mfa_code()
        self._update_mfa_progress()

    def update_mfa_codes_if_needed(self):
        current_slot = int(time.time() // 30)
        if self._mfa_last_slot == current_slot:
            self._update_mfa_progress()
            return
        self.update_mfa_codes()

    def _sync_mfa_title(self):
        self.mfa_title_label.setText(f"2FA（{self._mfa_count}）")

    def _format_mfa_selector_label(self, code) -> str:
        return code.name

    def _clear_mfa_detail(self):
        self._stop_mfa_code_flash()
        self.mfa_selector.setParent(None)
        layout = self.mfa_list.layout()
        if layout is None:
            layout = QVBoxLayout()
            layout.setContentsMargins(0, 0, 0, 0)
            layout.setSpacing(0)
            self.mfa_list.setLayout(layout)
            return layout

        while layout.count():
            item = layout.takeAt(0)
            widget = item.widget()
            if widget is not None:
                widget.setParent(None)
                widget.deleteLater()
        return layout

    def _render_empty_mfa_state(self):
        layout = self._clear_mfa_detail()
        empty_label = QLabel("暂无 2FA 条目")
        empty_label.setStyleSheet(
            "color: rgba(255, 255, 255, 0.55); padding: 8px;"
        )
        layout.addWidget(empty_label)

    def _render_selected_mfa_code(self):
        layout = self._clear_mfa_detail()
        code_id = self.mfa_selector.currentData()
        code = getattr(self, "_mfa_codes_by_id", {}).get(code_id)
        if code is None:
            self._render_empty_mfa_state()
            return

        row = self._create_mfa_row(code)
        layout.addWidget(row)

    def _on_mfa_selection_changed(self, _index: int):
        self.mfa_displays.clear()
        self._render_selected_mfa_code()

    def _create_mfa_row(self, code) -> QWidget:
        row = QFrame()
        row.setStyleSheet(
            """
            QFrame {
                background: rgba(255, 255, 255, 0.08);
                border: 1px solid rgba(255, 255, 255, 0.14);
                border-radius: 10px;
            }
            """
        )
        row_layout = QVBoxLayout(row)
        row_layout.setContentsMargins(8, 8, 8, 8)
        row_layout.setSpacing(6)

        header_layout = QHBoxLayout()
        header_layout.setContentsMargins(0, 0, 0, 0)

        self.mfa_selector.setToolTip("选择 2FA 条目")
        header_layout.addWidget(self.mfa_selector, 1)

        code_display = MFACodeDisplay(code.code)
        code_display.setReadOnly(True)
        code_display.setStyleSheet(CODE_DISPLAY)
        code_display.setAlignment(Qt.AlignmentFlag.AlignCenter)
        code_display.setToolTip("单击复制验证码")
        code_display.setCursor(Qt.CursorShape.PointingHandCursor)
        code_display.clicked.connect(
            lambda text=code.code, display=code_display: self._copy_mfa_code(
                text, display
            )
        )
        header_layout.addWidget(code_display)
        row_layout.addLayout(header_layout)

        self.mfa_displays[code.id] = {
            "row": row,
            "name_label": self.mfa_selector,
            "code_display": code_display,
        }
        return row

    def _copy_mfa_code(self, text: str, code_display: QLineEdit) -> None:
        clipboard = QApplication.clipboard()
        previously_blocked = clipboard.signalsBlocked()
        clipboard.blockSignals(True)
        try:
            clipboard.setText(text)
        finally:
            clipboard.blockSignals(previously_blocked)
        from ui.toast import ToastNotification

        self._flash_mfa_code_display(code_display)
        ToastNotification("2FA 验证码已复制", self, 1400).show_toast()

    def _flash_mfa_code_display(self, code_display: QLineEdit) -> None:
        self._stop_mfa_code_flash()
        self._mfa_flash_widget = code_display
        self._mfa_flash_phase = 0
        self._set_mfa_code_display_flash(True)

        timer = QTimer(self)
        timer.setInterval(90)
        timer.timeout.connect(self._advance_mfa_code_flash)
        timer.start()
        self._mfa_flash_timer = timer

    def _advance_mfa_code_flash(self) -> None:
        self._mfa_flash_phase += 1
        if self._mfa_flash_phase >= 4:
            self._set_mfa_code_display_flash(False)
            self._stop_mfa_code_flash()
            return
        self._set_mfa_code_display_flash(self._mfa_flash_phase % 2 == 0)

    def _set_mfa_code_display_flash(self, active: bool) -> None:
        code_display = getattr(self, "_mfa_flash_widget", None)
        if code_display is None:
            return
        flash_style = """
            background: rgba(10, 132, 255, 0.58);
            border: 1px solid rgba(120, 200, 255, 0.95);
            color: white;
        """ if active else ""
        code_display.setStyleSheet(CODE_DISPLAY + flash_style)

    def _stop_mfa_code_flash(self) -> None:
        timer = getattr(self, "_mfa_flash_timer", None)
        if timer is not None:
            timer.stop()
            timer.deleteLater()
            self._mfa_flash_timer = None
        self._mfa_flash_widget = None
        self._mfa_flash_phase = 0

    def _update_mfa_progress(self):
        elapsed = int(time.time()) % 30
        remaining = 30 - elapsed
        color = self._mfa_progress_color(remaining)
        self.mfa_progress.setValue(remaining)
        self.mfa_progress.setFormat(f"剩余 {remaining}s")
        self.mfa_progress.setStyleSheet(
            f"""
            QProgressBar {{
                background: rgba(255, 255, 255, 0.10);
                border: none;
                border-radius: 4px;
                color: rgba(255, 255, 255, 0.86);
                font-size: 10px;
                text-align: center;
            }}
            QProgressBar::chunk {{
                background: {color};
                border-radius: 4px;
            }}
            """
        )

    def _mfa_progress_color(self, remaining: int) -> str:
        if remaining <= 7:
            return "rgba(255, 69, 58, 0.95)"
        if remaining <= 15:
            return "rgba(255, 159, 10, 0.95)"
        return "rgba(52, 199, 89, 0.95)"

    def add_mfa_code(self):
        """Show dialog to add new MFA code"""
        dialog = QDialog(self)
        dialog.setWindowTitle("添加MFA")
        dialog.setMinimumWidth(300)
        dialog.setStyleSheet(DIALOG_STYLE)

        layout = QFormLayout(dialog)

        issuer_input = QLineEdit()
        issuer_input.setPlaceholderText("")
        name_input = QLineEdit()
        name_input.setPlaceholderText("名称")
        secret_input = QLineEdit()
        secret_input.setPlaceholderText("Secret")

        layout.setAlignment(Qt.AlignmentFlag.AlignLeft)
        layout.addRow("Issuer:", issuer_input)
        layout.addRow("Secret:", secret_input)
        layout.addRow("Name:", name_input)

        button_box = QDialogButtonBox(
            QDialogButtonBox.StandardButton.Ok
            | QDialogButtonBox.StandardButton.Cancel
        )
        button_box.accepted.connect(dialog.accept)
        button_box.rejected.connect(dialog.reject)
        layout.addRow(button_box)

        def validate_and_accept():
            if not issuer_input.text().strip() or not secret_input.text().strip():
                QMessageBox.warning(self, "错误", "请输入正确的值")
                return
            dialog.accept()

        button_box.accepted.disconnect()
        button_box.accepted.connect(validate_and_accept)

        if dialog.exec() == QDialog.DialogCode.Accepted:
            issuer = issuer_input.text().strip()
            secret = secret_input.text().strip()
            name = name_input.text().strip() if name_input.text().strip() else issuer

            try:
                self.clipboard_manager.add_mfa_code(name, secret, issuer)
                self.update_mfa_codes()
                QMessageBox.information(self, "成功", "已成功添加 MFA 验证码")
            except Exception as exc:
                QMessageBox.critical(self, "错误", f"添加 MFA 验证码失败：{exc}")
