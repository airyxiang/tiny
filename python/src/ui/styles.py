from ui import tokens as _t

# Window Styles
WINDOW_STYLE = """
    QMainWindow {
        background-color: #FFFFFF;
        border: 1px solid #CCCCCC;
        border-radius: 10px;
    }
"""

# Title Bar Styles
TITLE_BAR_STYLE = """
    QWidget {
        background-color: transparent;
    }
    
    QPushButton {
        background-color: transparent;
        border: none;
        padding: 4px;
    }
    
    QPushButton:hover {
        background-color: rgba(0, 0, 0, 0.1);
        border-radius: 4px;
    }
"""

# Content Styles
CONTENT_STYLE = """
    QWidget {
        background-color: transparent;
    }
"""

# Button Styles
BUTTON_STYLE = """
    QPushButton {
        background-color: #2f64e1;
        color: white;
        border: none;
        padding: 8px 16px;
        border-radius: 4px;
    }
    
    QPushButton:hover {
        background-color: #4b7ae3;
    }
    
    QPushButton:pressed {
        background-color: #2656c1;
    }
"""

SEARCH_STYLE = """
    QLineEdit {
        border: 1px solid rgba(255, 255, 255, 0.18);
        border-radius: 12px;
        padding: 7px 12px;
        background: rgba(255, 255, 255, 0.10);
        color: rgba(255, 255, 255, 0.90);
        margin: 6px;
    }
    QLineEdit::placeholder {
        color: rgba(255, 255, 255, 0.45);
    }
"""

PAST_STYLE = """
    QListWidget {
        background: rgba(255, 255, 255, 0.06);
        border: 1px solid rgba(255, 255, 255, 0.14);
        border-radius: 12px;
        padding: 8px;
    }
    QListWidget::item {
        color: rgba(255, 255, 255, 0.92);
        border-radius: 10px;
        margin: 4px;
        padding: 8px 12px;
        display: inline-block;
        float: left;
    }
    QListWidget::item:selected {
        background: rgba(10, 132, 255, 0.70);
        color: white;
    }
"""

SCROLL_STYLE = """
    QScrollArea {
        background: transparent;
        border: none;
    }
    QScrollArea QWidget {
        background: transparent;
    }
    QScrollBar:vertical {
        background: rgba(255, 255, 255, 0.06);
        width: 10px;
        border-radius: 5px;
    }
    QScrollBar:horizontal {
        background: rgba(255, 255, 255, 0.06);
        height: 10px;
        border-radius: 5px;
    }
    QScrollBar::handle:vertical {
        background: rgba(255, 255, 255, 0.22);
        border-radius: 5px;
        min-height: 22px;
    }
    QScrollBar::handle:horizontal {
        background: rgba(255, 255, 255, 0.22);
        border-radius: 5px;
        min-width: 22px;
    }
    QScrollBar::handle:vertical:hover,
    QScrollBar::handle:horizontal:hover {
        background: rgba(255, 255, 255, 0.34);
    }
    QScrollBar::add-line:vertical, QScrollBar::sub-line:vertical {
        height: 0px;
    }
    QScrollBar::add-line:horizontal, QScrollBar::sub-line:horizontal {
        width: 0px;
    }
    QScrollBar::add-page:vertical,
    QScrollBar::sub-page:vertical,
    QScrollBar::add-page:horizontal,
    QScrollBar::sub-page:horizontal {
        background: transparent;
    }
    QScrollBar::corner {
        background: transparent;
    }
"""

MFA_STYLE = """
    QFrame#mfa_content_container {
        background: rgba(255, 255, 255, 0.06);
        border: 1px solid rgba(255, 255, 255, 0.14);
        border-radius: 12px;
    }
    QFrame#mfa_content_container QWidget {
        background: transparent;
        border: none;
    }
    QFrame#mfa_content_container QLabel {
        color: rgba(255, 255, 255, 0.92);
        background: transparent;
        border: none;
    }
    QFrame#mfa_content_container QLineEdit {
        background: rgba(0, 0, 0, 0.35);
        border: 1px solid rgba(255, 255, 255, 0.18);
        border-radius: 10px;
        padding: 7px 10px;
        color: rgba(170, 255, 170, 0.95);
        font-family: Menlo, monospace;
    }
    QFrame#mfa_content_container QComboBox {
        background: rgba(255, 255, 255, 0.10);
        border: 1px solid rgba(255, 255, 255, 0.18);
        border-radius: 10px;
        color: rgba(255, 255, 255, 0.92);
        padding: 7px 30px 7px 10px;
    }
    QFrame#mfa_content_container QComboBox:hover {
        background: rgba(255, 255, 255, 0.15);
    }
    QFrame#mfa_content_container QComboBox:disabled {
        color: rgba(255, 255, 255, 0.46);
        background: rgba(255, 255, 255, 0.06);
    }
    QFrame#mfa_content_container QComboBox::drop-down {
        border: none;
        width: 28px;
    }
    QFrame#mfa_content_container QComboBox::down-arrow {
        image: none;
        border-left: 4px solid transparent;
        border-right: 4px solid transparent;
        border-top: 5px solid rgba(255, 255, 255, 0.78);
        margin-right: 10px;
    }
    QFrame#mfa_content_container QComboBox QAbstractItemView {
        background-color: #26262a;
        border: 1px solid rgba(255, 255, 255, 0.16);
        border-radius: 10px;
        color: #ffffff;
        selection-background-color: rgba(10, 132, 255, 0.70);
        selection-color: white;
        padding: 4px;
        outline: 0;
    }
    QFrame#mfa_content_container QComboBox QAbstractItemView::item {
        color: #ffffff;
        background-color: #26262a;
    }
    QFrame#mfa_content_container QComboBox QAbstractItemView::item:selected {
        color: #ffffff;
        background-color: #0a84ff;
    }
"""

BACKGROUND_STYLE = """
    #background {
        background: rgba(28, 28, 30, 0.88);
        border: 1px solid rgba(255, 255, 255, 0.16);
        border-radius: 14px;
    }
    QPushButton {
        background: transparent;
        color: rgba(255, 255, 255, 0.92);
        border: none;
    }
    QPushButton:hover {
        background: rgba(255, 255, 255, 0.10);
    }
    QWidget {
        background: transparent;
    }
"""

BACKGROUND_FRAME_STYLE = """
    QFrame#background {
        background: rgba(28, 28, 30, 0.88);
        border: 1px solid rgba(255, 255, 255, 0.16);
        border-radius: 14px;
    }
"""

CALCULATOR_STYLE = """
#calculator_panel {
        background: rgba(255, 255, 255, 0.06);
        border: 1px solid rgba(255, 255, 255, 0.14);
        border-radius: 14px;
        color: rgba(255, 255, 255, 0.92);
    }
    #calculator_panel QPushButton {
        background: rgba(255, 255, 255, 0.10);
        border-radius: 10px;
        min-height: 30px;
        font-size: 14px;
    }
    #calculator_panel QPushButton:hover {
        background: rgba(255, 255, 255, 0.16);
    }
    #calculator_panel QLineEdit {
        background: rgba(0, 0, 0, 0.35);
        border: 1px solid rgba(255, 255, 255, 0.18);
        border-radius: 10px;
        padding: 7px 10px;
        color: rgba(170, 255, 170, 0.95);
    }
    #calculator_panel QComboBox {
        background: rgba(255, 255, 255, 0.10);
        border: 1px solid rgba(255, 255, 255, 0.18);
        border-radius: 10px;
        padding: 7px 10px;
    }
    #calculator_panel QScrollBar:vertical {
        background: rgba(255, 255, 255, 0.06);
        width: 10px;
        border-radius: 5px;
    }
    #calculator_panel QScrollBar::handle:vertical {
        background: rgba(255, 255, 255, 0.22);
        border-radius: 5px;
        min-height: 22px;
    }
    #calculator_panel QScrollBar::handle:vertical:hover {
        background: rgba(255, 255, 255, 0.34);
    }
    #calculator_panel QScrollBar::add-line:vertical,
    #calculator_panel QScrollBar::sub-line:vertical {
        height: 0px;
    }
    #calculator_panel QScrollBar::add-page:vertical,
    #calculator_panel QScrollBar::sub-page:vertical {
        background: transparent;
    }
"""

EDITOR_STYLE = """
    QPlainTextEdit {
        background-color: #3a3a3a;
        color: #ffffff;
        border: none;
        selection-background-color: #214283;
        font-family: "Menlo", monospace;
        font-size: 12px;
    }
"""

CONVERSION_STYLE = """
    background: rgba(0, 0, 0, 100);
    border: 1px solid #555;
    border-radius: 5px;
    padding: 5px;
    color: #00ff00;
"""

CONVERSION_SECTION_STYLE = f"""
    QToolButton {{
        background: {_t.SURFACE};
        border: 1px solid {_t.BORDER};
        border-radius: {_t.RADIUS_SM}px;
        color: {_t.TEXT_PRIMARY};
        font-weight: 600;
        padding: {_t.SPACE_SM}px;
        text-align: left;
    }}
    QToolButton:hover {{
        background: {_t.SURFACE_HOVER};
    }}
"""

EDITOR_TOOLBAR_BUTTON_STYLE = f"""
    QPushButton {{
        background: {_t.SURFACE};
        border: 1px solid {_t.BORDER};
        border-radius: {_t.RADIUS_SM}px;
        color: {_t.TEXT_SECONDARY};
        padding: 0px;
    }}
    QPushButton:hover {{
        background: {_t.SURFACE_HOVER};
        color: {_t.TEXT_PRIMARY};
    }}
    QPushButton:pressed {{
        background: rgba(255, 255, 255, 0.18);
        color: {_t.TEXT_PRIMARY};
    }}
    QPushButton:checked {{
        background: rgba(10, 132, 255, 0.24);
        border-color: rgba(10, 132, 255, 0.72);
        color: {_t.TEXT_PRIMARY};
    }}
    QPushButton#editorLockButton:checked {{
        background: rgba(255, 159, 10, 0.22);
        border-color: rgba(255, 159, 10, 0.70);
        color: rgba(255, 214, 153, 0.98);
    }}
    QPushButton:disabled {{
        color: {_t.TEXT_MUTED};
        background: rgba(255, 255, 255, 0.03);
        border-color: rgba(255, 255, 255, 0.08);
    }}
"""

INPUT_STYLE = """
    QWidget {
        background: transparent;
        border: none;
        border-radius: 0px;
        margin-top: 0px;
    }
"""

ADJUST_STYLE = """
    QSlider {
        background: transparent;
        height: 20px;
    }
    QSlider::groove:horizontal {
        background: rgba(255, 255, 255, 50);
        height: 4px;
        border-radius: 2px;
    }
    QSlider::handle:horizontal {
        background: white;
        width: 10px;
        margin: -3px 0;
        border-radius: 5px;
    }
"""

CODE_DISPLAY = """
    background: rgba(0, 0, 0, 0.35);
    border: 1px solid rgba(255, 255, 255, 0.18);
    border-radius: 10px;
    padding: 7px 10px;
    color: rgba(170, 255, 170, 0.95);
    font-family: Menlo, monospace;
    max-width: 120px;
"""

FAVORITES_STYLE = """
    QListWidget {
        background: rgba(255, 255, 255, 0.06);
        border: 1px solid rgba(255, 255, 255, 0.14);
        border-radius: 12px;
        padding: 8px;
    }
    QListWidget::item {
        background: rgba(255, 255, 255, 0.10);
        color: rgba(255, 255, 255, 0.92);
        border-radius: 10px;
        margin: 3px 4px;
        padding: 7px 10px;
    }
    QListWidget::item:selected {
        background: rgba(10, 132, 255, 0.70);
        color: white;
    }
"""

DIALOG_STYLE = """
    QDialog, QInputDialog {
        background: rgba(100, 100, 100, 110);
        border: 1px solid rgba(255, 255, 255, 50);
        border-radius: 10px;
    }
    QDialog QFrame, QInputDialog QFrame {
        background: transparent;
        border: none;
    }
    QDialog QWidget#qt_inputdialog_container, QInputDialog QWidget#qt_inputdialog_container {
        background: transparent;
        border: none;
    }
    QDialog QLabel, QInputDialog QLabel {
        color: white;
        background: transparent;
        border: none;
        padding: 10px;
    }
    QDialog QLineEdit, QInputDialog QLineEdit {
        background: rgba(255, 255, 255, 180);
        border: 1px solid #555;
        border-radius: 5px;
        padding: 8px;
        margin: 5px 10px;
        color: #333;
        font-size: 13px;
    }
    QDialog QPushButton, QInputDialog QPushButton {
        background: rgba(255, 255, 255, 30);
        border: 1px solid rgba(255, 255, 255, 50);
        border-radius: 5px;
        color: white;
        padding: 8px 20px;
        margin: 10px;
        min-width: 80px;
    }
    QDialog QPushButton:hover, QInputDialog QPushButton:hover {
        background: rgba(255, 255, 255, 50);
    }
    QDialog QPushButton:pressed, QInputDialog QPushButton:pressed {
        background: rgba(255, 255, 255, 70);
    }
"""

RIGHT_BUTTON_MENU = """
    QMenu {
        background-color: #f5f5f5;  /* 背景颜色 */
        border: 1px solid #ccc;    /* 边框 */
        padding: 5px;               /* 内边距 */
    }
    QMenu::item {
        padding: 5px 20px;          /* 菜单项内边距 */
        color: #333;                /* 文字颜色 */
    }
    QMenu::item:selected {
        background-color: #e0e0e0;  /* 选中项背景色 */
    }
    QMenu::item:disabled {
        color: #999;                /* 禁用项文字颜色 */
    }
"""

# Dark context menu that matches the floating panel (built from design tokens).
CONTEXT_MENU_STYLE = f"""
    QMenu {{
        background-color: {_t.PANEL_BG};
        border: 1px solid {_t.BORDER};
        border-radius: {_t.RADIUS_MD}px;
        padding: {_t.SPACE_XS}px;
    }}
    QMenu::item {{
        padding: {_t.SPACE_SM}px {_t.SPACE_MD}px;
        margin: 1px {_t.SPACE_XS}px;
        border-radius: {_t.RADIUS_SM}px;
        color: {_t.TEXT_PRIMARY};
    }}
    QMenu::item:selected {{
        background-color: {_t.ACCENT_SELECTED};
        color: white;
    }}
    QMenu::item:disabled {{
        color: {_t.TEXT_MUTED};
    }}
    QMenu::separator {{
        height: 1px;
        background: {_t.BORDER};
        margin: {_t.SPACE_XS}px {_t.SPACE_SM}px;
    }}
"""

# Subtle placeholder text used for empty / no-result states.
EMPTY_STATE_STYLE = f"""
    color: {_t.TEXT_MUTED};
    background: transparent;
    border: none;
    font-size: 13px;
"""
