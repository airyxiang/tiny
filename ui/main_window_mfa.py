import time

from PyQt6.QtCore import Qt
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
    QProgressBar,
    QVBoxLayout,
    QWidget,
)

from .styles import CODE_DISPLAY, DIALOG_STYLE


class MainWindowMFAMixin:
    def update_mfa_codes(self):
        """更新 MFA 验证码显示"""
        codes = self.mfa_service.get_all_codes()
        self._mfa_last_slot = int(time.time() // 30)
        self._mfa_count = len(codes)

        layout = self.mfa_list.layout()
        if layout is None:
            layout = QVBoxLayout()
            layout.setContentsMargins(8, 8, 8, 8)
            layout.setSpacing(10)
            self.mfa_list.setLayout(layout)
        else:
            while layout.count():
                item = layout.takeAt(0)
                widget = item.widget()
                if widget is not None:
                    widget.setParent(None)
                    widget.deleteLater()
        self.mfa_displays.clear()
        self._sync_mfa_toggle_text()

        if not codes:
            empty_label = QLabel("暂无 2FA 条目")
            empty_label.setStyleSheet(
                "color: rgba(255, 255, 255, 0.55); padding: 8px;"
            )
            layout.addWidget(empty_label)
            return

        for code in codes:
            row = self._create_mfa_row(code)
            layout.addWidget(row)

        layout.addStretch()
        self._update_mfa_progress()

    def update_mfa_codes_if_needed(self):
        current_slot = int(time.time() // 30)
        if self._mfa_last_slot == current_slot:
            self._update_mfa_progress()
            return
        self.update_mfa_codes()

    def toggle_mfa_dropdown(self, checked=None):
        self.mfa_expanded = bool(checked)
        self.mfa_scroll_area.setVisible(self.mfa_expanded)
        self._sync_mfa_toggle_text()

    def _sync_mfa_toggle_text(self):
        count = getattr(self, "_mfa_count", len(getattr(self, "mfa_displays", {})))
        if self.mfa_expanded:
            self.mfa_toggle_button.setText(f"▼ 2FA（{count}）")
            self.mfa_toggle_button.setToolTip("点击收起并遮蔽 2FA 验证码")
        else:
            self.mfa_toggle_button.setText(f"▶ 2FA 已遮蔽（{count}）")
            self.mfa_toggle_button.setToolTip("点击展开 2FA 验证码")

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

        name_label = QLabel(code.name)
        name_label.setStyleSheet(
            "color: rgba(255, 255, 255, 0.92); background: transparent; border: none;"
        )
        header_layout.addWidget(name_label, 1)

        code_display = QLineEdit(code.code)
        code_display.setReadOnly(True)
        code_display.setStyleSheet(CODE_DISPLAY)
        code_display.setAlignment(Qt.AlignmentFlag.AlignCenter)
        code_display.setToolTip("双击复制验证码")
        code_display.mouseDoubleClickEvent = (
            lambda _, text=code.code: QApplication.clipboard().setText(text)
        )
        header_layout.addWidget(code_display)
        row_layout.addLayout(header_layout)

        progress = QProgressBar()
        progress.setRange(0, 30)
        progress.setTextVisible(True)
        progress.setFixedHeight(16)
        row_layout.addWidget(progress)

        self.mfa_displays[code.id] = {
            "row": row,
            "name_label": name_label,
            "code_display": code_display,
            "progress": progress,
        }
        return row

    def _update_mfa_progress(self):
        if not getattr(self, "mfa_displays", None):
            return
        elapsed = int(time.time()) % 30
        remaining = 30 - elapsed
        color = self._mfa_progress_color(remaining)
        for display in self.mfa_displays.values():
            progress = display.get("progress") if isinstance(display, dict) else None
            if progress is None:
                continue
            progress.setValue(remaining)
            progress.setFormat(f"剩余 {remaining}s")
            progress.setStyleSheet(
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
