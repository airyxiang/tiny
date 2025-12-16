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
        border: 1px solid #555;
        border-radius: 15px;
        padding: 5px 15px;
        background: rgba(255, 255, 255, 200);
        color: #333;
        margin: 5px;
    }
"""

PAST_STYLE = """
    QListWidget {
        background: rgba(0, 0, 0, 50);
        border: 1px solid rgba(255, 255, 255, 50);
        border-radius: 5px;
        padding: 5px;
    }
    QListWidget::item {
        color: #1f1f1f;
        border-radius: 5px;
        margin: 3px;
        padding: 5px 10px;
        display: inline-block;
        float: left;
    }
    QListWidget::item:selected {
        background: rgba(0, 120, 215, 180);
        color: white;
    }
"""

SCROLL_STYLE = """
    QScrollArea {
        background: transparent;
        border: none;
    }
    QScrollBar:vertical {
        background: rgba(255, 255, 255, 30);
        width: 10px;
        border-radius: 5px;
    }
    QScrollBar::handle:vertical {
        background: rgba(255, 255, 255, 60);
        border-radius: 5px;
        min-height: 20px;
    }
    QScrollBar::add-line:vertical, QScrollBar::sub-line:vertical {
        height: 0px;
    }
"""

MFA_STYLE = """
    QWidget {
        background: rgba(0, 0, 0, 50);
        border: 1px solid rgba(255, 255, 255, 50);
        border-radius: 5px;
        padding: 5px;
    }
    QLabel {
        color: white;
        background: transparent;
        border: none;
    }
    QLineEdit {
        background: rgba(0, 0, 0, 100);
        border: 1px solid #555;
        border-radius: 5px;
        padding: 5px;
        color: #00ff00;
        font-family: monospace;
    }
"""

BACKGROUND_STYLE = """
    #background {
        background: qlineargradient(x1:0, y1:0, x2:1, y2:1,
            stop:0 rgba(40, 40, 40, 230),
            stop:1 rgba(80, 80, 80, 230));
        border-radius: 10px;
    }
    QPushButton {
        background: transparent;
        color: white;
        border: none;
    }
    QPushButton:hover {
        background: rgba(255, 255, 255, 30);
    }
    QWidget {
        background: transparent;
    }
"""

BACKGROUND_FRAME_STYLE = """
    QFrame#background {
        background: qlineargradient(x1:0, y1:0, x2:1, y2:1,
            stop:0 rgba(40, 40, 40, 230),
            stop:1 rgba(80, 80, 80, 230));
        border-radius: 10px;
    }
"""

CALCULATOR_STYLE = """
    QWidget {
        background: rgba(255, 255, 255, 20);
        border-radius: 10px;
        color: white;
    }
    QPushButton {
        background: rgba(255, 255, 255, 30);
        border-radius: 5px;
        min-height: 30px;
        font-size: 14px;
    }
    QPushButton:hover {
        background: rgba(255, 255, 255, 50);
    }
    QLineEdit {
        background: rgba(0, 0, 0, 100);
        border: 1px solid #555;
        border-radius: 5px;
        padding: 5px;
        color: #00ff00;
    }
    QComboBox {
        background: rgba(255, 255, 255, 30);
        border: 1px solid #555;
        border-radius: 5px;
        padding: 5px;
    }
"""

EDITOR_STYLE = """
    QPlainTextEdit {
        background-color: #2b2b2b;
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

INPUT_STYLE = """
    QWidget {
        background: transparent;
        border: none;
        border-radius: 0px;
        margin-top: 0px;
    }
"""

SMALL_BUTTON_STYLE = """
    QPushButton {
        background: transparent;
        border: none;
        border-radius: 2px;
        padding: 0px;
        padding-right: 15px;
        margin: 5px;
        min-width: 15px;
        min-height: 15px;
        max-width: 15px;
        max-height: 15px;
    }
    QPushButton:hover {
        background: rgba(255, 255, 255, 30);
    }
    QPushButton:pressed {
        background: rgba(255, 255, 255, 50);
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
    background: rgba(0, 0, 0, 100);
    border: 1px solid #555;
    border-radius: 5px;
    padding: 5px;
    color: #00ff00;
    font-family: monospace;
    max-width: 100px;
"""

FAVORITES_STYLE = """
    QListWidget {
        background: rgba(0, 0, 0, 50);
        border: 1px solid rgba(255, 255, 255, 50);
        border-radius: 5px;
        padding: 5px;
    }
    QListWidget::item {
        background: rgba(255, 255, 255, 180);
        color: #1f1f1f;
        border-radius: 5px;
        margin: 2px 5px;
        padding: 5px;
    }
    QListWidget::item:selected {
        background: rgba(0, 120, 215, 180);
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
