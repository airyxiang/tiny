import base64
import hashlib
import logging
import platform
from typing import Optional

from PyQt6.QtCore import QObject, Qt, QTimer, pyqtSignal
from PyQt6.QtGui import QImage
from PyQt6.QtWidgets import QApplication, QMessageBox

from app.constants import (
    CONTENT_TYPE_FILE,
    CONTENT_TYPE_IMAGE,
    CONTENT_TYPE_TEXT,
    CONTENT_TYPE_URL,
    DEFAULT_MAX_ITEMS,
    FEATURE_NAMES,
)
from core.clipboard.image_payload import encode_raw_rgba_image_payload
from core.database.models import ImageTextExtraction
from core.database import ClipboardItem, DB
from core.services.container import ServiceContainer, build_service_container

logger = logging.getLogger(__name__)


class ClipboardManager(QObject):
    content_changed = pyqtSignal(object)
    sensitive_state_changed = pyqtSignal(bool, str)

    FEATURES = FEATURE_NAMES

    def __init__(
        self,
        max_items: int = DEFAULT_MAX_ITEMS,
        *,
        services: Optional[ServiceContainer] = None,
        db: Optional[DB] = None,
    ):
        super().__init__()
        if services is None:
            database = db if db is not None else DB()
            services = build_service_container(
                database,
                max_items=max_items,
            )
        self.services = services
        self.db = services.db
        self.history_service = services.history
        self.settings_service = services.settings
        self.sensitive_service = services.sensitive
        self.mfa_service = services.mfa
        self._last_sensitive_active: Optional[bool] = None
        self._clipboard_change_scheduled = False
        self._clipboard_change_in_progress = False
        self._clipboard_change_needs_rerun = False
        self._clipboard_last_signature: Optional[str] = None
        self._clipboard_poll_timer: Optional[QTimer] = None
        # Give macOS pasteboard a bit more time to settle before reading.
        self._clipboard_read_delay_ms = 120 if platform.system() == "Darwin" else 60
        self._image_retry_attempts = 0
        self._image_retry_max_attempts = 4
        self._image_retry_delay_ms = 180 if platform.system() == "Darwin" else 80
        self._image_mime_preference = (
            "image/png",
            "image/tiff",
            "image/jpeg",
            "image/jpg",
            "image/bmp",
            "image/gif",
            "image/webp",
        )

        # 检查 macOS 权限
        if platform.system() == 'Darwin':
            self._check_macos_permissions()

        self.clipboard = QApplication.clipboard()

        self.clipboard.dataChanged.connect(self._schedule_clipboard_change)
        self._start_clipboard_polling()
        self._encrypt_existing_sensitive()

    def _schedule_clipboard_change(self) -> None:
        if self._clipboard_change_in_progress:
            self._clipboard_change_needs_rerun = True
            return
        if self._clipboard_change_scheduled:
            return

        self._clipboard_change_scheduled = True
        logger.debug("Scheduling clipboard refresh")
        QTimer.singleShot(self._clipboard_read_delay_ms, self._on_clipboard_change)

    @staticmethod
    def _is_application_active() -> bool:
        app = QApplication.instance()
        if app is None:
            return True
        return app.applicationState() == Qt.ApplicationState.ApplicationActive

    def _start_clipboard_polling(self) -> None:
        self._clipboard_last_signature = self._build_clipboard_signature()
        timer = QTimer(self)
        timer.setInterval(500)
        timer.timeout.connect(self._poll_clipboard_signature)
        timer.start()
        self._clipboard_poll_timer = timer

    def _build_clipboard_signature(self) -> Optional[str]:
        try:
            if self.clipboard.ownsClipboard() and self._is_application_active():
                return None
        except Exception:
            pass

        try:
            change_count = self.clipboard.changeCount()
        except Exception:
            change_count = None

        if change_count is not None:
            return f"change:{change_count}"

        mime_data = self.clipboard.mimeData()
        if not mime_data:
            return None

        try:
            if mime_data.hasImage():
                image_bytes = self._extract_image_bytes_from_mime_data(mime_data)
                if image_bytes:
                    digest = hashlib.sha256(image_bytes[:8192]).hexdigest()
                    return f"image:{digest}:{len(image_bytes)}"
                return "image"

            if mime_data.hasUrls():
                urls = mime_data.urls() or []
                joined = "\n".join(
                    url.toString() for url in urls if url is not None and url.isValid()
                )
                digest = hashlib.sha256(joined.encode("utf-8")).hexdigest()
                return f"urls:{digest}:{len(joined)}"

            if mime_data.hasText():
                text = mime_data.text() or ""
                sample = text[:8192]
                digest = hashlib.sha256(sample.encode("utf-8")).hexdigest()
                return f"text:{digest}:{len(text)}"

            return None
        except Exception:
            logger.exception("Failed to build clipboard signature")
            return None

    def _poll_clipboard_signature(self) -> None:
        current = self._build_clipboard_signature()
        previous = self._clipboard_last_signature
        if current is None or current == previous:
            return

        self._clipboard_last_signature = current
        logger.debug("Clipboard signature changed; scheduling refresh")
        self._schedule_clipboard_change()

    def _extract_image_bytes_from_mime_data(self, mime_data) -> Optional[bytes]:
        try:
            formats = [str(fmt) for fmt in mime_data.formats()]
        except Exception:
            logger.exception("Failed to read image MIME formats")
            return None

        for image_format in self._image_mime_preference:
            if image_format not in formats:
                continue
            try:
                raw = bytes(mime_data.data(image_format))
            except Exception:
                logger.exception(f"Failed to read clipboard MIME data: {image_format}")
                continue
            if raw:
                return raw

        for image_format in formats:
            normalized_format = image_format.lower()
            is_known_image_format = normalized_format.startswith("image/") or any(
                token in normalized_format
                for token in ("tiff", "png", "jpeg", "jpg", "bmp", "gif", "webp")
            )
            if not is_known_image_format:
                continue
            try:
                raw = bytes(mime_data.data(image_format))
            except Exception:
                logger.exception(f"Failed to read clipboard MIME data: {image_format}")
                continue
            if raw:
                return raw

        return None

    def _encode_clipboard_image_from_qimage(self) -> Optional[str]:
        try:
            image = self.clipboard.image()
        except Exception:
            logger.exception("Failed to read clipboard image")
            return None

        if image is None or image.isNull():
            return None
        if not isinstance(image, QImage):
            return None

        return encode_raw_rgba_image_payload(image)

    def _encode_clipboard_image_from_mime_data(self, mime_data) -> Optional[str]:
        raw = self._extract_image_bytes_from_mime_data(mime_data)
        if not raw:
            return None
        return base64.b64encode(raw).decode("ascii")

    def _schedule_image_retry(self) -> bool:
        if self._image_retry_attempts >= self._image_retry_max_attempts:
            return False

        self._image_retry_attempts += 1
        logger.info(
            f"Clipboard image payload unavailable, scheduling retry {self._image_retry_attempts}/"
            f"{self._image_retry_max_attempts}."
        )
        QTimer.singleShot(self._image_retry_delay_ms, self._schedule_clipboard_change)
        return True

    def _on_clipboard_change(self) -> None:
        self._clipboard_change_scheduled = False
        self._clipboard_change_in_progress = True

        try:
            try:
                if self.clipboard.ownsClipboard() and self._is_application_active():
                    return
            except Exception:
                pass

            mime_data = self.clipboard.mimeData()
            if not mime_data:
                return

            item = None
            try:
                if mime_data.hasUrls():
                    urls = mime_data.urls()
                    if urls:
                        local_paths: list[str] = []
                        remote_urls: list[str] = []
                        for url in urls:
                            if not url.isValid():
                                continue
                            if url.isLocalFile():
                                local_path = url.toLocalFile()
                                if local_path:
                                    local_paths.append(local_path)
                            else:
                                remote_urls.append(url.toString())

                        if local_paths:
                            item = ClipboardItem(
                                content="\n".join(local_paths),
                                content_type=CONTENT_TYPE_FILE,
                            )
                        elif remote_urls and not mime_data.hasImage():
                            item = ClipboardItem(
                                content="\n".join(remote_urls),
                                content_type=CONTENT_TYPE_URL,
                            )

                if item is None and mime_data.hasImage():
                    encoded = self._encode_clipboard_image_from_mime_data(mime_data)
                    if not encoded:
                        encoded = self._encode_clipboard_image_from_qimage()
                    if encoded:
                        self._image_retry_attempts = 0
                        item = ClipboardItem(
                            content=encoded,
                            content_type=CONTENT_TYPE_IMAGE,
                        )
                    else:
                        if self._schedule_image_retry():
                            return
                        self._image_retry_attempts = 0
                        logger.warning(
                            "Clipboard image skipped because no safe image MIME payload was available."
                        )
                        return

                if item is None and mime_data.hasText():
                    self._image_retry_attempts = 0
                    content = mime_data.text()
                    if content and content.strip():
                        item = ClipboardItem(
                            content=content,
                            content_type=CONTENT_TYPE_TEXT,
                        )
                elif item is not None:
                    self._image_retry_attempts = 0
            except Exception:
                logger.exception("Failed to process clipboard content")
                return

            if not item:
                return

            logger.debug(
                "Captured clipboard item: type=%s chars=%s",
                item.content_type,
                len(item.content or ""),
            )
            try:
                recorded_item, _created = self.history_service.record(
                    item,
                    prepare_new=self._apply_encryption_flag,
                )
            except Exception:
                logger.exception("Failed to persist clipboard item")
                return

            self.content_changed.emit(recorded_item)
        finally:
            self._clipboard_change_in_progress = False
            if self._clipboard_change_needs_rerun:
                self._clipboard_change_needs_rerun = False
                self._schedule_clipboard_change()
            self._reevaluate_sensitive_state()

    def _load_sensitive_settings(self) -> None:
        self.sensitive_service.reload()

    def reload_sensitive_settings(self) -> None:
        self._load_sensitive_settings()
        self._last_sensitive_active = None
        self._encrypt_existing_sensitive()
        self._reevaluate_sensitive_state()

    def _apply_encryption_flag(self, item) -> None:
        self.sensitive_service.apply_encryption_flag(item)

    def _encrypt_existing_sensitive(self) -> None:
        self.sensitive_service.encrypt_existing(
            self.items,
            self.history_service.update,
        )

    def save_sensitive_settings(
        self,
        keywords: list[str],
        panel_hidden: bool,
        indicator_enabled: bool,
        indicator_corner: str,
    ) -> None:
        self.sensitive_service.save_settings(
            keywords=keywords,
            panel_hidden=panel_hidden,
            indicator_enabled=indicator_enabled,
            indicator_corner=indicator_corner,
        )
        self._last_sensitive_active = None
        self._encrypt_existing_sensitive()
        self._reevaluate_sensitive_state()

    def is_feature_enabled(self, name: str) -> bool:
        return self.settings_service.is_feature_enabled(name)

    def set_feature_enabled(self, name: str, enabled: bool) -> None:
        self.settings_service.set_feature_enabled(name, enabled)

    def set_shift_enter_plain(self, enabled: bool) -> None:
        self.settings_service.shift_enter_plain = bool(enabled)

    def set_window_pinned(self, pinned: bool) -> None:
        self.settings_service.window_pinned = bool(pinned)

    @property
    def max_items(self) -> int:
        return self.history_service.max_items

    @property
    def items(self) -> list[ClipboardItem]:
        return self.history_service.items

    @property
    def favorite_items(self) -> list[ClipboardItem]:
        return self.history_service.favorite_items

    @property
    def window_pinned(self) -> bool:
        return self.settings_service.window_pinned

    @property
    def shift_enter_plain(self) -> bool:
        return self.settings_service.shift_enter_plain

    @property
    def sensitive_keywords(self) -> list[str]:
        return self.sensitive_service.keywords

    @property
    def sensitive_panel_hidden(self) -> bool:
        return self.sensitive_service.panel_hidden

    @property
    def sensitive_indicator_enabled(self) -> bool:
        return self.sensitive_service.indicator_enabled

    @property
    def sensitive_indicator_corner(self) -> str:
        return self.sensitive_service.indicator_corner

    def _is_sensitive(self, text: Optional[str]) -> bool:
        return self.sensitive_service.is_sensitive(text)

    def is_panel_hidden(self, item) -> bool:
        return self.sensitive_service.is_panel_hidden(item)

    def _read_current_clipboard_text(self) -> str:
        try:
            md = self.clipboard.mimeData()
        except Exception:
            return ""
        if md is None:
            return ""
        if md.hasText():
            return md.text() or ""
        if md.hasUrls():
            parts = []
            for u in md.urls():
                if not u.isValid():
                    continue
                parts.append(u.toLocalFile() if u.isLocalFile() else u.toString())
            return "\n".join(parts)
        return ""

    def _reevaluate_sensitive_state(self) -> None:
        text = self._read_current_clipboard_text()
        active = self._is_sensitive(text)
        if active == self._last_sensitive_active:
            return
        self._last_sensitive_active = active
        self.sensitive_state_changed.emit(active, text if active else "")

    def get_image_payload(self, item_id) -> Optional[str]:
        return self.history_service.get_image_payload(item_id)

    def get_image_text_extraction(
        self,
        content_hash: str,
    ) -> Optional[ImageTextExtraction]:
        return self.history_service.get_image_text_extraction(content_hash)

    def save_image_text_extraction(
        self,
        extraction: ImageTextExtraction,
    ) -> None:
        self.history_service.save_image_text_extraction(extraction)

    def _load_from_db(self):
        self.history_service.reload()

    def load_more(self, count: Optional[int] = None) -> int:
        return self.history_service.load_more(count)

    def has_more_items(self) -> bool:
        try:
            return self.history_service.has_more_items()
        except Exception:
            logger.exception("Failed to count clipboard items")
            return False

    def set_max_items(self, max_items: int) -> None:
        self.history_service.set_max_items(max_items)

    def search(self, query, tags=None):
        return self.history_service.search(query, tags)

    def pin_item(self, item_id):
        self.history_service.pin_item(item_id)

    def touch_item(self, item_id: int) -> Optional[ClipboardItem]:
        return self.history_service.touch_item(item_id)

    def add_favorite(self, item_id, tag):
        """添加收藏项"""
        if not tag or len(tag) > 20:
            return
        self.history_service.add_favorite(item_id, [tag])

    def _check_macos_permissions(self):
        """检查 macOS 剪贴板权限"""
        try:
            # 尝试访问剪贴板，这会触发系统权限请求
            test_clipboard = QApplication.clipboard()
            _ = test_clipboard.text()
        except Exception:
            QMessageBox.warning(
                None,
                "权限请求",
                "请在系统偏好设置中允许应用访问剪贴板。\n"
                "路径：系统偏好设置 -> 安全性与隐私 -> 隐私 -> 剪贴板"
            )

    # 暂时用不到
    def remove_favorite_by_id(self, item_id):
        """通过标签删除收藏项"""
        self.history_service.remove_favorite(item_id)

    def update_favorite_tag(self, item_id, new_tag):
        """更新收藏标签
        Args:
            item_id: 要更新的项目ID
            new_tag: 新的标签内容
        """
        self.history_service.update_favorite_tags(item_id, [new_tag])

    def add_mfa_code(self, name, secret, issuer):
        return self.mfa_service.add_secret(name, secret, issuer)
