import base64

from PyQt6.QtCore import Qt, QSize, QEvent
from PyQt6.QtGui import QPixmap, QAction, QIcon, QKeySequence, QShortcut
from PyQt6.QtWidgets import QMainWindow, QWidget, QVBoxLayout, QApplication, QLineEdit, QHBoxLayout, QLabel, \
    QScrollArea, QGridLayout, QFrame, QListWidgetItem, QInputDialog, QMenu

from .calculator import CalculatorWidget
from .favorites_list import FavoritesList
from .list_widgets import DraggableListWidget
from .styles import TITLE_BAR_STYLE, SEARCH_STYLE, PAST_STYLE, SCROLL_STYLE, MFA_STYLE, BACKGROUND_STYLE, \
    BACKGROUND_FRAME_STYLE, CALCULATOR_STYLE, CODE_DISPLAY, FAVORITES_STYLE
from .title import CustomTitleBar


class ClipboardGUI(QMainWindow):
    def __init__(self, clipboard_manager):
        super().__init__()
        self.clipboard_manager = clipboard_manager
        self.clipboard_manager.content_changed.connect(self.update_list)
        self.init_ui()
        self.old_pos = None
        self.is_top = False  # 初始化为非置顶状态

        # 修改窗口标志，添加可调整大小的标志
        self.setWindowFlags(
            Qt.WindowType.FramelessWindowHint |
            Qt.WindowType.WindowMaximizeButtonHint |
            Qt.WindowType.WindowMinimizeButtonHint
        )

        # 设置窗口属性，允许在失去焦点时继续运行
        self.setAttribute(Qt.WidgetAttribute.WA_QuitOnClose, False)
        self.setAttribute(Qt.WidgetAttribute.WA_MacAlwaysShowToolWindow, True)

        # 移除这行，因为已经在main.py中设置了全局监听
        # QApplication.instance().clipboard().dataChanged.connect(self.clipboard_manager._on_clipboard_change)
        self.update_list()

        self.setWindowFlags(Qt.WindowType.FramelessWindowHint | Qt.WindowType.WindowMaximizeButtonHint)

        # 添加本地快捷键 Command+W 响应最小化
        # self.shortcut_minimize = QShortcut(QKeySequence(MIN), self)
        # self.shortcut_minimize.activated.connect(self.hideToBackground)

        self.shortcut_search = QShortcut(QKeySequence("Ctrl+F"), self)
        self.shortcut_search.activated.connect(self.focus_search)

        # 设置全局热键
        # self.setup_global_hotkey()

    # def setup_global_hotkey(self):
    #     """设置全局热键"""
    #     try:
    #         # 注册全局热键 Control+Option+Command+I
    #         keyboard.add_hotkey(SHOW, self.show_and_activate)
    #     except Exception as e:
    #         print(f"设置全局热键失败: {e}")

    def focus_search(self):
        """将焦点设置到搜索框"""
        self.search_input.setFocus()
        self.search_input.selectAll()

    def showEvent(self, event):
        """窗口显示时触发"""
        super().showEvent(event)
        self.focus_search()

    def focusInEvent(self, event):
        """窗口获得焦点时触发"""
        super().focusInEvent(event)
        self.focus_search()

    def hideToBackground(self):
        """隐藏窗口但保持程序运行"""
        self.setWindowState(self.windowState() | Qt.WindowState.WindowMinimized)
        self.hide()

    def show_and_activate(self):
        """显示并激活窗口"""
        self.show()
        self.setWindowState(self.windowState() & ~Qt.WindowState.WindowMinimized | Qt.WindowState.WindowActive)
        self.raise_()
        self.activateWindow()

    def toggle_window_top(self):
        self.is_top = not self.is_top  # 切换状态
        if self.is_top:
            self.setWindowFlags(self.windowFlags() | Qt.WindowType.WindowStaysOnTopHint)
            self.title_bar.pin_button.setStyleSheet(TITLE_BAR_STYLE)
        else:
            self.setWindowFlags(self.windowFlags() & ~Qt.WindowType.WindowStaysOnTopHint)
            self.title_bar.pin_button.setStyleSheet(TITLE_BAR_STYLE)
        self.show()  # 重新显示窗口

    def init_ui(self):
        # 设置窗口属性
        self.setWindowFlags(Qt.WindowType.FramelessWindowHint)
        self.setAttribute(Qt.WidgetAttribute.WA_TranslucentBackground)

        # 主容器
        container = QWidget()
        self.setCentralWidget(container)
        main_layout = QVBoxLayout(container)
        main_layout.setContentsMargins(0, 0, 0, 0)

        # 创建一个圆角背景框
        background = QFrame()
        background.setObjectName("background")
        bg_layout = QVBoxLayout(background)
        bg_layout.setContentsMargins(10, 10, 10, 10)

        # 添加自定义标题栏
        self.title_bar = CustomTitleBar(self)
        bg_layout.addWidget(self.title_bar)

        # 搜索框
        self.search_input = QLineEdit()
        self.search_input.setPlaceholderText('搜索内容或标签...')
        self.search_input.textChanged.connect(self.search_items)
        self.search_input.setStyleSheet(SEARCH_STYLE)
        # 添加键盘事件过滤器
        self.search_input.installEventFilter(self)
        # bg_layout.addWidget(self.search_input)

        # 中间区域容器
        middle_container = QWidget()
        middle_layout = QHBoxLayout(middle_container)

        # 左侧剪贴板列表
        clipboard_container = QWidget()
        clipboard_layout = QHBoxLayout(clipboard_container)

        self.list_widget = DraggableListWidget()
        self.list_widget.setStyleSheet(PAST_STYLE)
        self.list_widget.itemClicked.connect(self.show_item_content)  # 添加点击事件处理
        self.list_widget.itemDoubleClicked.connect(self.copy_item_to_clipboard)
        self.list_widget.installEventFilter(self)  # 为列表控件添加事件过滤器
        clipboard_layout.addWidget(self.list_widget)

        # 右侧区域
        right_container = QWidget()
        right_layout = QVBoxLayout(right_container)

        right_layout.addWidget(self.search_input)

        # MFA 区域
        mfa_label = QLabel("MFA")
        mfa_label.setStyleSheet("color: white;")
        right_layout.addWidget(mfa_label)

        # 创建滚动区域
        scroll_area = QScrollArea()
        scroll_area.setWidgetResizable(True)
        scroll_area.setStyleSheet(SCROLL_STYLE)

        # 修改 MFA 显示区域
        mfa_container = QWidget()
        mfa_layout = QGridLayout(mfa_container)
        mfa_layout.setSpacing(10)

        self.mfa_displays = {}
        self.mfa_list = QWidget()
        self.mfa_list.setStyleSheet(MFA_STYLE)

        scroll_area.setWidget(self.mfa_list)
        right_layout.addWidget(scroll_area)

        # 收藏区域
        favorites_label = QLabel("Favorites")
        favorites_label.setStyleSheet("color: white;")
        right_layout.addWidget(favorites_label)

        # 修改这部分代码
        self.favorites_list = FavoritesList(self.clipboard_manager, self)
        self.favorites_list.setStyleSheet(FAVORITES_STYLE)  # 使用新的样式
        right_layout.addWidget(self.favorites_list)
        self.favorites_list.itemClicked.connect(self.show_favorite_content)
        # 添加到中间布局
        middle_layout.addWidget(clipboard_container, 7)
        middle_layout.addWidget(right_container, 3)

        bg_layout.addWidget(middle_container)
        # 设置整体样式
        self.setStyleSheet(BACKGROUND_STYLE)

        # 设置背景框架的样式
        background.setStyleSheet(BACKGROUND_FRAME_STYLE)

        # 底部计算器区域
        self.calculator = CalculatorWidget()
        self.calculator.setStyleSheet(CALCULATOR_STYLE)
        bg_layout.addWidget(self.calculator)

        main_layout.addWidget(background)

        # 设置窗口大小和位置
        self.resize(1200, 800)
        screen = self.screen().geometry()
        x = (screen.width() - self.width()) // 2
        y = (screen.height() - self.height()) // 2
        self.move(x, y)
        self.update_favorites()

    def copy_item_to_clipboard(self, item):
        item_id = item.data(Qt.ItemDataRole.UserRole)
        clipboard = QApplication.clipboard()

        # 临时断开剪贴板信号连接，避免重复提示
        clipboard.blockSignals(True)

        # 获取并复制内容
        for clipboard_item in self.clipboard_manager.items:
            if clipboard_item.id == item_id:
                if clipboard_item.content_type == "text":
                    clipboard.setText(clipboard_item.content)
                elif clipboard_item.content_type == "image":
                    try:
                        img_data = base64.b64decode(clipboard_item.content)
                        pixmap = QPixmap()
                        pixmap.loadFromData(img_data)
                        clipboard.setPixmap(pixmap)
                    except Exception as e:
                        print(f"复制图片时出错: {str(e)}")
                elif clipboard_item.content_type == "url":
                    clipboard.setText(clipboard_item.content)
                elif clipboard_item.content_type == "file-promise":
                    clipboard.setText(clipboard_item.content)
                elif clipboard_item.content_type == "binary":
                    # 二进制数据可能无法直接复制
                    print("无法复制二进制数据")
                break

        # 恢复信号连接
        clipboard.blockSignals(False)

        # 手动更新计算器显示
        if hasattr(self, 'calculator'):
            self.calculator.on_clipboard_change()

        # 手动显示提示
        # from ui.toast import ToastNotification
        # toast = ToastNotification("复制成功", self, 3000)
        # toast.show_toast()
        self.show_copy_success_toast()

        # self.list_widget.setContextMenuPolicy(Qt.ContextMenuPolicy.CustomContextMenu)
        # self.list_widget.customContextMenuRequested.connect(self.show_context_menu)

    def mousePressEvent(self, event):
        if event.button() == Qt.MouseButton.LeftButton:
            self.old_pos = event.globalPosition().toPoint()

    def mouseMoveEvent(self, event):
        if self.old_pos:
            delta = event.globalPosition().toPoint() - self.old_pos
            self.move(self.pos() + delta)
            self.old_pos = event.globalPosition().toPoint()

    def mouseReleaseEvent(self, event):
        self.old_pos = None

    def setOpacity(self, opacity):
        value = opacity / 100.0
        self.setWindowOpacity(value)

    def update_list(self):
        self.list_widget.clear()
        for item in self.clipboard_manager.items:
            list_item = QListWidgetItem()
            if item.content_type == "text":
                list_item.setText(item.content[:100] + "..." if len(item.content) > 100 else item.content)
            elif item.content_type == "image":
                try:
                    img_data = base64.b64decode(item.content)
                    pixmap = QPixmap()
                    pixmap.loadFromData(img_data)

                    # 创建图标
                    icon = QIcon(pixmap.scaled(QSize(100, 100), Qt.AspectRatioMode.KeepAspectRatio))
                    list_item.setIcon(icon)
                    list_item.setText("[图片]")
                except Exception as e:
                    print(f"显示图片时出错: {str(e)}")
                    list_item.setText("[图片加载失败]")
            elif item.content_type == "url":
                # 处理URL类型
                list_item.setText("[URL] " + (item.content[:80] + "..." if len(item.content) > 80 else item.content))
                # 可以设置一个URL图标
                list_item.setIcon(QIcon.fromTheme("text-html"))
            elif item.content_type == "file-promise":
                # 处理文件引用
                list_item.setText(
                    "[文件] " + (item.content.split('/')[-1] if '/' in item.content else item.content[:80]))
                # 可以设置一个文件图标
                list_item.setIcon(QIcon.fromTheme("text-x-generic"))
            elif item.content_type == "binary":
                # 处理二进制数据
                list_item.setText("[二进制数据]")
                # 可以设置一个二进制图标
                list_item.setIcon(QIcon.fromTheme("application-octet-stream"))
            else:
                # 处理其他未知类型
                list_item.setText(f"[{item.content_type}] 未知类型")

            if item.pinned:
                list_item.setBackground(Qt.GlobalColor.yellow)

            list_item.setData(Qt.ItemDataRole.UserRole, item.id)
            self.list_widget.addItem(list_item)

    def search_items(self):
        query = self.search_input.text()
        results = self.clipboard_manager.search(query)
        self.list_widget.clear()
        for item in results:
            list_item = QListWidgetItem()
            if item.content_type == "text":
                list_item.setText(item.content[:100] + "..." if len(item.content) > 100 else item.content)
            elif item.content_type == "image":
                try:
                    image_data = base64.b64decode(item.content)
                    pixmap = QPixmap()
                    pixmap.loadFromData(image_data)

                    icon = QIcon(pixmap)
                    list_item.setIcon(icon)
                    list_item.setText("[图片]")
                except Exception as e:
                    print(f"显示图片时出错: {str(e)}")
                    list_item.setText("[图片加载失败]")
            elif item.content_type == "url":
                list_item.setText("[URL] " + (item.content[:80] + "..." if len(item.content) > 80 else item.content))
            elif item.content_type == "file-promise":
                list_item.setText(
                    "[文件] " + (item.content.split('/')[-1] if '/' in item.content else item.content[:80]))
            elif item.content_type == "binary":
                list_item.setText("[二进制数据]")
            else:
                list_item.setText(f"[{item.content_type}] 未知类型")

            if item.pinned:
                list_item.setBackground(Qt.GlobalColor.yellow)

            list_item.setData(Qt.ItemDataRole.UserRole, item.id)
            self.list_widget.addItem(list_item)

    def show_context_menu(self, position):
        menu = QMenu()
        item = self.list_widget.itemAt(position)
        if item:
            item_id = item.data(Qt.ItemDataRole.UserRole)

            copy_action = QAction("复制", self)
            copy_action.triggered.connect(lambda: self.copy_item(item_id))

            pin_action = QAction("置顶", self)
            pin_action.triggered.connect(lambda: self.pin_item(item_id))

            add_tag_action = QAction("添加标签", self)
            add_tag_action.triggered.connect(lambda: self.add_tag(item_id))

            menu.addAction(copy_action)
            menu.addAction(pin_action)
            menu.addAction(add_tag_action)

            menu.exec(self.list_widget.mapToGlobal(position))

    def copy_item(self, item_id):
        for item in self.clipboard_manager.items:
            if item.id == item_id:
                clipboard = QApplication.clipboard()
                # 临时断开剪贴板信号连接，避免重复提示
                clipboard.blockSignals(True)

                if item.content_type == "text":
                    clipboard.setText(item.content)
                elif item.content_type == "image":
                    try:
                        img_data = base64.b64decode(item.content)
                        pixmap = QPixmap()
                        pixmap.loadFromData(img_data)
                        clipboard.setPixmap(pixmap)
                    except Exception as e:
                        print(f"复制图片时出错: {str(e)}")
                elif item.content_type == "url":
                    clipboard.setText(item.content)
                elif item.content_type == "file-promise":
                    clipboard.setText(item.content)
                elif item.content_type == "binary":
                    # 二进制数据可能无法直接复制
                    print("无法复制二进制数据")

                # 恢复信号连接
                clipboard.blockSignals(False)

                # 手动更新计算器显示
                if hasattr(self, 'calculator'):
                    self.calculator.on_clipboard_change()

                # 手动显示提示
                # from ui.toast import ToastNotification
                # toast = ToastNotification("复制成功", self, 3000)
                # toast.show_toast()
                self.show_copy_success_toast()
                break

    def pin_item(self, item_id):
        self.clipboard_manager.pin_item(item_id)
        self.update_list()

    def add_tag(self, item_id):
        tag, ok = QInputDialog.getText(
            self,
            '添加标签',
            '请输入标签名称:',
            text=''
        )
        if ok and tag:
            self.clipboard_manager.add_tag(item_id, tag)
            self.update_list()

    def closeEvent(self, event):
        # 关闭窗口时最小化到系统托盘而不是退出
        event.ignore()
        self.hide()

    def hideEvent(self, event):
        # 不需要再次调用ignore和hide，这可能导致问题
        super().hideEvent(event)
        # 确保窗口隐藏时继续监听剪贴板
        # self.clipboard_manager._on_clipboard_change()

    def show_item_content(self, item):
        """在右侧文本编辑区域显示选中项的完整内容"""
        item_id = item.data(Qt.ItemDataRole.UserRole)
        for clipboard_item in self.clipboard_manager.items:
            if clipboard_item.id == item_id:
                if clipboard_item.content_type == "text":
                    self.calculator.result_display.setPlainText(clipboard_item.content)
                else:  # image
                    self.calculator.result_display.setPlainText("[图片内容]")
                break

    def update_mfa_codes(self):
        """更新 MFA 验证码显示"""
        from core.mfa import MFAService
        codes = MFAService.get_all_codes()

        # 清理旧的布局和部件
        if self.mfa_list.layout():
            QWidget().setLayout(self.mfa_list.layout())

        # 创建新布局
        layout = QGridLayout()
        self.mfa_list.setLayout(layout)
        self.mfa_displays.clear()

        # 添加新的 MFA 显示项
        for i, code in enumerate(codes):
            name_label = QLabel(code.name)
            name_label.setStyleSheet("color: white;")

            code_display = QLineEdit(code.code)
            code_display.setReadOnly(True)
            code_display.setStyleSheet(CODE_DISPLAY)
            code_display.setAlignment(Qt.AlignmentFlag.AlignCenter)
            code_display.mouseDoubleClickEvent = lambda _, text=code.code: QApplication.clipboard().setText(text)

            layout.addWidget(name_label, i, 0)
            layout.addWidget(code_display, i, 1)

            self.mfa_displays[code.name] = code_display
            self.mfa_displays[code.name + "_label"] = name_label

    def toggle_maximize(self):
        """切换窗口最大化状态"""
        if self.isMaximized():
            self.showNormal()
            self.title_bar.max_button.setText("+")
        else:
            self.showMaximized()
            # self.title_bar.max_button.setText("□")

    # def mousePressEvent(self, event):
    #     """处理鼠标按下事件"""
    #     if event.button() == Qt.MouseButton.LeftButton:
    #         # 双击标题栏最大化
    #         if event.position().y() <= self.title_bar.height():
    #             if event.timestamp() - getattr(self, '_last_click', 0) < QApplication.doubleClickInterval():
    #                 self.toggle_maximize()
    #             self._last_click = event.timestamp()
    #         self.old_pos = event.globalPosition().toPoint()

    # 添加以下方法来处理窗口大小调整
    def resizeEvent(self, event):
        """处理窗口大小调整事件"""
        super().resizeEvent(event)
        # 更新背景框的大小
        if hasattr(self, 'background'):
            self.background.setGeometry(0, 0, self.width(), self.height())

    def update_favorites(self):
        self.favorites_list.clear()
        for item in self.clipboard_manager.items:
            # 只显示有标签的项
            if item.tags:  # 因为现在tags是单个字符串而不是列表
                favorite_item = QListWidgetItem()
                # 设置标签显示文本
                display_text = f" {item.tags} "  # 添加空格以增加内边距效果
                favorite_item.setText(display_text)

                # 设置项目数据
                favorite_item.setData(Qt.ItemDataRole.UserRole, item.id)
                self.favorites_list.addItem(favorite_item)

    def show_favorite_content(self, item):
        item_id = item.data(Qt.ItemDataRole.UserRole)
        for clipboard_item in self.clipboard_manager.items:
            if clipboard_item.id == item_id:
                if clipboard_item.content_type == "text":
                    self.calculator.result_display.setPlainText(clipboard_item.content)
                elif clipboard_item.content_type == "image":
                    self.calculator.result_display.setPlainText("[图片内容]")
                else:
                    self.calculator.result_display.setPlainText(f"[{clipboard_item.content_type}]")
                break

    def show_copy_success_toast(self):
        """显示统一的复制成功提示"""
        from ui.toast import ToastNotification
        toast = ToastNotification("复制成功", self, 3000)
        toast.show_toast()

    def eventFilter(self, obj, event):
        """事件过滤器，处理搜索框和列表的键盘事件"""
        if obj == self.search_input and event.type() == QEvent.Type.KeyPress:
            if event.key() == Qt.Key.Key_Down:
                # 当按下向下键时，将焦点转移到列表区域
                self.list_widget.setFocus()
                # 如果列表中有项目，选中第一项
                if self.list_widget.count() > 0:
                    self.list_widget.setCurrentRow(0)
                return True
            # elif event.key() == Qt.Key.Key_Return or event.key() == Qt.Key.Key_Enter:
            #     # 当按下回车键时，如果有选中项则复制并隐藏窗口
            #     if self.list_widget.count() > 0:
            #         current_item = self.list_widget.item(0)  # 获取第一个项目
            #         if current_item:
            #             self.copy_item_to_clipboard(current_item)
            #             self.hide()  # 隐藏窗口
            #     return True
        if obj == self.list_widget and event.type() == QEvent.Type.KeyPress:
            if event.key() == Qt.Key.Key_Return or event.key() == Qt.Key.Key_Enter:
                # 当在列表中按下回车键时，复制当前选中项并隐藏窗口
                current_item = self.list_widget.currentItem()
                if current_item:
                    self.copy_item_to_clipboard(current_item)
                    self.hideToBackground()  # 隐藏窗口
                return True
        return super().eventFilter(obj, event)