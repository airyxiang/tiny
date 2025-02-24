import sys
from PyQt6.QtWidgets import QApplication
from clipboard_manager import ClipboardManager
from clipboard_gui import ClipboardGUI

def main():
    app = QApplication(sys.argv)
    
    clipboard_manager = ClipboardManager()
    window = ClipboardGUI(clipboard_manager)
    window.setOpacity(0.7)  # 0.0 到 1.0 之间
    window.show()
    
    sys.exit(app.exec())

if __name__ == '__main__':
    main()