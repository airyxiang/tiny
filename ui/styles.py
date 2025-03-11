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
