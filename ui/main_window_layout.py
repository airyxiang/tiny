from PyQt6.QtCore import Qt, QSize
from PyQt6.QtGui import QGuiApplication
from PyQt6.QtWidgets import (
    QCheckBox,
    QComboBox,
    QFrame,
    QHBoxLayout,
    QLabel,
    QLineEdit,
    QProgressBar,
    QPushButton,
    QSizePolicy,
    QToolButton,
    QVBoxLayout,
    QWidget,
)

from .calculator import CalculatorWidget
from .favorites_list import FavoritesList
from .list_widgets import ClipboardItemDelegate, DraggableListWidget
from .styles import (
    BACKGROUND_FRAME_STYLE,
    BACKGROUND_STYLE,
    CALCULATOR_STYLE,
    FAVORITES_STYLE,
    MFA_STYLE,
    PAST_STYLE,
    SCROLL_STYLE,
    SEARCH_STYLE,
)
from .title import CustomTitleBar


class MainWindowLayoutMixin:
    def init_ui(self):
        self.setWindowFlags(Qt.WindowType.FramelessWindowHint)
        self.setAttribute(Qt.WidgetAttribute.WA_TranslucentBackground)
        # The panel docks at the screen top; on notched displays Qt would otherwise
        # inject the 32px safe area as a top margin once it slides in, shrinking
        # the central widget.
        self.setAttribute(
            Qt.WidgetAttribute.WA_ContentsMarginsRespectsSafeArea, False
        )

        container = QWidget()
        self.setCentralWidget(container)
        main_layout = QVBoxLayout(container)
        main_layout.setContentsMargins(0, 0, 0, 0)

        self.background = QFrame()
        self.background.setObjectName("background")
        bg_layout = QVBoxLayout(self.background)
        bg_layout.setContentsMargins(10, 10, 10, 10)

        self.title_bar = CustomTitleBar(self)
        bg_layout.addWidget(self.title_bar)

        self._build_search_input()

        self.middle_container = QWidget()
        self.middle_layout = QHBoxLayout(self.middle_container)
        self.middle_layout.setContentsMargins(0, 0, 0, 0)
        self.middle_layout.setSpacing(12)
        self.clipboard_panel = self._build_clipboard_panel()
        self.right_panel = self._build_right_panel()
        self.middle_layout.addWidget(self.clipboard_panel, 7)
        self.middle_layout.addWidget(self.right_panel, 3)
        bg_layout.addWidget(self.middle_container, 3)

        self.setStyleSheet(BACKGROUND_STYLE)
        self.background.setStyleSheet(BACKGROUND_FRAME_STYLE)

        self.calculator = CalculatorWidget(
            clipboard_manager=self.clipboard_manager,
        )
        self.calculator.setStyleSheet(CALCULATOR_STYLE)
        bg_layout.addWidget(self.calculator, 2)

        main_layout.addWidget(self.background)
        self._apply_initial_window_geometry()
        self._apply_minimal_mode()
        self._apply_feature_visibility()
        self.update_favorites()

    def _apply_feature_visibility(self) -> None:
        """Show/hide optional modules according to the feature switches."""
        manager = self.clipboard_manager
        self.mfa_section.setVisible(manager.is_feature_enabled("mfa"))
        self.favorites_section.setVisible(manager.is_feature_enabled("favorites"))
        if not self._minimal_mode:
            self.calculator.setVisible(manager.is_feature_enabled("calculator"))

    def _build_search_input(self) -> None:
        self.search_input = QLineEdit()
        self.search_input.setPlaceholderText("搜索内容或标签...")
        self.search_input.textChanged.connect(self.search_items)
        self.search_input.setStyleSheet(SEARCH_STYLE)
        self.search_input.installEventFilter(self)

        self.minimal_search_input = QLineEdit()
        self.minimal_search_input.setPlaceholderText("搜索剪贴板...")
        self.minimal_search_input.textChanged.connect(self.search_items)
        self.minimal_search_input.setStyleSheet(SEARCH_STYLE)
        self.minimal_search_input.installEventFilter(self)
        self.minimal_search_input.hide()

    def _build_clipboard_panel(self) -> QWidget:
        clipboard_container = QWidget()
        clipboard_layout = QVBoxLayout(clipboard_container)
        clipboard_layout.setContentsMargins(0, 0, 0, 0)
        clipboard_layout.setSpacing(10)
        clipboard_layout.addWidget(self.minimal_search_input)

        self.filter_container = QWidget()
        filter_layout = QHBoxLayout(self.filter_container)
        filter_layout.setContentsMargins(10, 6, 10, 6)
        filter_layout.setSpacing(30)

        self.filter_all_checkbox = QCheckBox("全部")
        self.filter_image_checkbox = QCheckBox("图片")
        self.filter_text_checkbox = QCheckBox("文本")
        self.filter_object_checkbox = QCheckBox("对象")
        self.filter_link_checkbox = QCheckBox("链接")

        self.filter_all_checkbox.setChecked(True)
        self._type_filter_checkboxes = [
            self.filter_image_checkbox,
            self.filter_text_checkbox,
            self.filter_object_checkbox,
            self.filter_link_checkbox,
        ]

        for checkbox in [self.filter_all_checkbox] + self._type_filter_checkboxes:
            checkbox.setStyleSheet(
                "QCheckBox { color: white; padding: 0px 6px; }"
                "QCheckBox::indicator { width: 12px; height: 12px; }"
            )
            checkbox.setFixedWidth(64)
            filter_layout.addWidget(checkbox)
        filter_layout.addStretch()

        self.view_toggle_button = QToolButton()
        self.view_toggle_button.setCheckable(True)
        self.view_toggle_button.setToolTip("切换视图")
        self.view_toggle_button.setToolButtonStyle(
            Qt.ToolButtonStyle.ToolButtonTextBesideIcon
        )
        self.view_toggle_button.setStyleSheet(
            "QToolButton { color: white; padding: 0px 8px; }"
            "QToolButton:checked { background: rgba(255, 255, 255, 0.15); }"
        )
        self.view_toggle_button.toggled.connect(self._on_view_toggle)
        filter_layout.addWidget(self.view_toggle_button)

        self.filter_all_checkbox.toggled.connect(self._on_filter_all_toggled)
        for checkbox in self._type_filter_checkboxes:
            checkbox.toggled.connect(self._on_filter_specific_toggled)

        clipboard_layout.addWidget(self.filter_container)

        self.list_widget = DraggableListWidget()
        self.list_widget.setStyleSheet(PAST_STYLE)
        self.list_widget.setIconSize(QSize(48, 48))
        self.list_widget.setItemDelegate(ClipboardItemDelegate(self.list_widget))
        self.list_widget.currentItemChanged.connect(
            self._on_clipboard_current_item_changed
        )
        self.list_widget.itemDoubleClicked.connect(self.copy_from_clipboard_items)
        self.list_widget.itemClicked.connect(self._on_clipboard_item_clicked)
        self.list_widget.compareRequested.connect(self._on_compare_requested)
        self.list_widget.verticalScrollBar().valueChanged.connect(
            self._maybe_load_more_history
        )
        self.list_widget.setContextMenuPolicy(
            Qt.ContextMenuPolicy.CustomContextMenu
        )
        self.list_widget.customContextMenuRequested.connect(
            self._show_clipboard_context_menu
        )
        self.list_widget.installEventFilter(self)
        self.view_toggle_button.blockSignals(True)
        self.view_toggle_button.setChecked(self._clipboard_view_mode == "list")
        self.view_toggle_button.blockSignals(False)
        self._apply_clipboard_view_mode()
        clipboard_layout.addWidget(self.list_widget)

        return clipboard_container

    def _build_right_panel(self) -> QWidget:
        right_container = QWidget()
        right_layout = QVBoxLayout(right_container)
        right_layout.addWidget(self.search_input)

        # MFA module (toggleable via feature switch).
        self.mfa_section = QWidget()
        mfa_section_layout = QVBoxLayout(self.mfa_section)
        mfa_section_layout.setContentsMargins(0, 0, 0, 0)

        mfa_header_layout = QHBoxLayout()
        mfa_header_layout.setContentsMargins(0, 0, 0, 0)

        self.mfa_title_label = QLabel("2FA（0）")
        self.mfa_title_label.setStyleSheet(
            """
            QLabel {
                color: white;
                background: transparent;
                border: none;
            }
            """
        )
        mfa_header_layout.addWidget(self.mfa_title_label)

        self.add_mfa_button = QPushButton("+")
        self.add_mfa_button.setStyleSheet(
            """
            QPushButton {
                color: white;
                background: transparent;
                border-radius: 3px;
                padding: 0px 3px;
            }
            QPushButton:hover {
                background: rgba(255, 255, 255, 0.1);
            }
            """
        )
        self.add_mfa_button.setFixedSize(20, 20)
        self.add_mfa_button.clicked.connect(self.add_mfa_code)
        mfa_header_layout.addStretch()
        mfa_header_layout.addWidget(self.add_mfa_button)
        mfa_section_layout.addLayout(mfa_header_layout)

        self.mfa_content_container = QFrame()
        self.mfa_content_container.setObjectName("mfa_content_container")
        self.mfa_content_container.setStyleSheet(SCROLL_STYLE + MFA_STYLE)
        mfa_content_layout = QVBoxLayout(self.mfa_content_container)
        mfa_content_layout.setContentsMargins(8, 8, 8, 8)
        mfa_content_layout.setSpacing(8)

        self.mfa_selector = QComboBox()
        self.mfa_selector.setObjectName("mfa_selector")
        self.mfa_selector.view().setStyleSheet(
            """
            QAbstractItemView {
                background-color: #26262a;
                color: #ffffff;
                border: 1px solid rgba(255, 255, 255, 0.16);
                selection-background-color: #0a84ff;
                selection-color: #ffffff;
            }
            QAbstractItemView::item {
                color: #ffffff;
                background-color: #26262a;
            }
            QAbstractItemView::item:selected {
                color: #ffffff;
                background-color: #0a84ff;
            }
            """
        )
        self.mfa_selector.setSizePolicy(
            QSizePolicy.Policy.Expanding,
            QSizePolicy.Policy.Fixed,
        )
        self.mfa_selector.currentIndexChanged.connect(
            self._on_mfa_selection_changed
        )

        self.mfa_displays = {}
        self.mfa_list = QWidget()
        self.mfa_list.setObjectName("mfa_detail_area")
        self.mfa_list.setStyleSheet("background: transparent; border: none;")
        mfa_list_layout = QVBoxLayout()
        mfa_list_layout.setContentsMargins(0, 0, 0, 0)
        mfa_list_layout.setSpacing(0)
        self.mfa_list.setLayout(mfa_list_layout)
        mfa_content_layout.addWidget(self.mfa_list)

        self.mfa_progress = QProgressBar()
        self.mfa_progress.setRange(0, 30)
        self.mfa_progress.setTextVisible(True)
        self.mfa_progress.setFixedHeight(16)
        mfa_content_layout.addWidget(self.mfa_progress)
        mfa_section_layout.addWidget(self.mfa_content_container)
        right_layout.addWidget(self.mfa_section)

        # Favorites module (toggleable via feature switch).
        self.favorites_section = QWidget()
        favorites_section_layout = QVBoxLayout(self.favorites_section)
        favorites_section_layout.setContentsMargins(0, 0, 0, 0)

        favorites_label = QLabel("Favorites")
        favorites_label.setStyleSheet("color: white;")
        favorites_section_layout.addWidget(favorites_label)

        self.favorites_list = FavoritesList(self.clipboard_manager, self)
        self.favorites_list.setStyleSheet(FAVORITES_STYLE)
        self.favorites_list.installEventFilter(self)
        self.favorites_list.itemClicked.connect(self.show_favorite_content)
        self.favorites_list.itemDoubleClicked.connect(self.copy_from_favorite)
        favorites_section_layout.addWidget(self.favorites_list)
        right_layout.addWidget(self.favorites_section)

        return right_container

    def _apply_initial_window_geometry(self) -> None:
        self._set_locked_size(1200, 820)
        screen = self.screen() or QGuiApplication.primaryScreen()
        if screen is None:
            return
        geometry = screen.geometry()
        x = geometry.left() + (geometry.width() - self.width()) // 2
        y = geometry.top()
        self.move(x, y)

    def toggle_minimal_mode(self, enabled: bool) -> None:
        self._minimal_mode = bool(enabled)
        if self._minimal_mode:
            self._normal_size_before_minimal = (self.width(), self.height())
            self._saved_clipboard_view_mode = self._clipboard_view_mode
            self._clipboard_view_mode = "list"
            self.search_input.clear()
            self.minimal_search_input.clear()
            target_width = max(420, self.width() // 2)
            self._set_locked_size(target_width, self.height())
        else:
            self._clipboard_view_mode = self._saved_clipboard_view_mode
            self.minimal_search_input.clear()
            if self._normal_size_before_minimal is not None:
                width, height = self._normal_size_before_minimal
                self._set_locked_size(width, height)
            self._normal_size_before_minimal = None

        self._apply_minimal_mode()
        self.refresh_views()

    def _apply_minimal_mode(self) -> None:
        self.minimal_search_input.setVisible(self._minimal_mode)
        self.search_input.setVisible(not self._minimal_mode)
        self.filter_container.setVisible(not self._minimal_mode)
        self.right_panel.setVisible(not self._minimal_mode)
        calculator_on = self.clipboard_manager.is_feature_enabled("calculator")
        self.calculator.setVisible(not self._minimal_mode and calculator_on)

        self._apply_clipboard_view_mode()
        self.title_bar.set_minimal_mode(self._minimal_mode)

        if self._minimal_mode:
            self.minimal_search_input.setFocus()
            self.minimal_search_input.selectAll()
            if self.list_widget.currentRow() < 0 and self.list_widget.count() > 0:
                self.list_widget.setCurrentRow(0)
