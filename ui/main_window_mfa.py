import time

from PyQt6.QtCore import Qt
from PyQt6.QtWidgets import (
    QApplication,
    QDialog,
    QDialogButtonBox,
    QFormLayout,
    QGridLayout,
    QLabel,
    QLineEdit,
    QMessageBox,
)

from core.mfa import MFAService

from .styles import CODE_DISPLAY, DIALOG_STYLE


class MainWindowMFAMixin:
    def update_mfa_codes(self):
        """更新 MFA 验证码显示"""
        codes = MFAService.get_all_codes()
        self._mfa_last_slot = int(time.time() // 30)

        layout = self.mfa_list.layout()
        if layout is None:
            layout = QGridLayout()
            self.mfa_list.setLayout(layout)
        else:
            while layout.count():
                item = layout.takeAt(0)
                widget = item.widget()
                if widget is not None:
                    widget.setParent(None)
                    widget.deleteLater()
        self.mfa_displays.clear()

        for row_index, code in enumerate(codes):
            name_label = QLabel(code.name)
            name_label.setStyleSheet("color: white;")

            code_display = QLineEdit(code.code)
            code_display.setReadOnly(True)
            code_display.setStyleSheet(CODE_DISPLAY)
            code_display.setAlignment(Qt.AlignmentFlag.AlignCenter)
            code_display.mouseDoubleClickEvent = (
                lambda _, text=code.code: QApplication.clipboard().setText(text)
            )

            layout.addWidget(name_label, row_index, 0)
            layout.addWidget(code_display, row_index, 1)

            self.mfa_displays[code.name] = code_display
            self.mfa_displays[code.name + "_label"] = name_label

    def update_mfa_codes_if_needed(self):
        current_slot = int(time.time() // 30)
        if self._mfa_last_slot == current_slot:
            return
        self.update_mfa_codes()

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
                QMessageBox.information(self, "Success", "MFA code added successfully")
            except Exception as exc:
                QMessageBox.critical(self, "Error", f"Failed to add MFA code: {exc}")
