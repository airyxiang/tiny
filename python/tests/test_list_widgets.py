from PyQt6.QtWidgets import QApplication

from ui.list_widgets import DraggableListWidget


def test_card_layout_fills_default_width_and_falls_back_when_narrow():
    app = QApplication.instance() or QApplication([])
    widget = DraggableListWidget()
    widget.setSpacing(10)
    widget.set_layout_padding(24)
    widget.set_max_item_width(None)
    widget.set_column_count(4)
    widget.set_auto_column_counts([4, 3, 2, 1], min_item_width=180)

    try:
        widget.resize(804, 300)
        widget.show()
        app.processEvents()
        widget._apply_three_column_layout()

        default_available = max(1, widget.viewport().width() - 24)
        expected_four_column_width = (default_available - 30) // 4
        assert expected_four_column_width >= 180
        assert widget._last_item_width == expected_four_column_width
        assert (
            default_available
            - 30
            - widget._last_item_width * 4
        ) < 4

        widget.resize(700, 300)
        app.processEvents()
        widget._apply_three_column_layout()

        narrow_available = max(1, widget.viewport().width() - 24)
        assert (narrow_available - 30) // 4 < 180
        expected_three_column_width = (narrow_available - 20) // 3
        assert expected_three_column_width >= 180
        assert widget._last_item_width == expected_three_column_width
    finally:
        widget.close()
        assert app is not None
