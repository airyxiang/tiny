import base64
import hashlib
import json as _json
import logging
import platform
from datetime import datetime
from typing import Optional

from PyQt6.QtCore import QObject, Qt, QTimer, pyqtSignal
from PyQt6.QtGui import QImage
from PyQt6.QtWidgets import QApplication, QMessageBox

from core.clipboard.image_payload import encode_raw_rgba_image_payload
from core.database import ClipboardItem, DB
from core.security import crypto

logger = logging.getLogger(__name__)


class ClipboardManager(QObject):
    content_changed = pyqtSignal(object)
    sensitive_state_changed = pyqtSignal(bool, str)

    _SENSITIVE_TEXT_TYPES = frozenset({"text", "url", "file-promise"})
    _SENSITIVE_CORNERS = frozenset(
        {"top-left", "top-right", "bottom-left", "bottom-right"}
    )

    def __init__(self, max_items=100):
        super().__init__()
        self.max_items = max_items
        self.items = []
        self.favorite_items = []
        self.db = DB()
        self._sensitive_patterns: list[str] = []
        self._sensitive_panel_hidden: bool = True
        self._sensitive_indicator_enabled: bool = True
        self._sensitive_indicator_corner: str = "bottom-right"
        self._last_sensitive_active: Optional[bool] = None
        self._paste_on_enter: bool = True
        self._shift_enter_plain: bool = True
        self._window_pinned: bool = True
        self._load_sensitive_settings()
        self._load_paste_on_enter_setting()
        self._load_window_pinned_setting()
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
        self._load_from_db()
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
                                content_type="file-promise",
                            )
                        elif remote_urls and not mime_data.hasImage():
                            item = ClipboardItem(
                                content="\n".join(remote_urls),
                                content_type="url",
                            )

                if item is None and mime_data.hasImage():
                    encoded = self._encode_clipboard_image_from_mime_data(mime_data)
                    if not encoded:
                        encoded = self._encode_clipboard_image_from_qimage()
                    if encoded:
                        self._image_retry_attempts = 0
                        item = ClipboardItem(content=encoded, content_type="image")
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
                        item = ClipboardItem(content=content, content_type="text")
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
            # Hash the captured payload now (while we still hold it in memory) so
            # dedup keeps working for images even though their content is loaded
            # lazily and is empty on in-memory items afterwards.
            item.content_hash = self._hash_content(item.content)
            for existing in self.items:
                if existing.content_type != item.content_type:
                    continue
                existing_hash = self._effective_hash(existing)
                if existing_hash is None or existing_hash != item.content_hash:
                    continue
                existing.timestamp = datetime.now()
                existing.content_hash = existing_hash
                self._update_in_db(existing)
                self.items.remove(existing)
                self.items.insert(0, existing)
                self.content_changed.emit(existing)
                return

            self._apply_encryption_flag(item)
            try:
                item.id = self._save_to_db(item)
            except Exception:
                logger.exception("Failed to persist clipboard item")
                return

            self.items.insert(0, item)
            self._trim_items_to_limit()
            self.content_changed.emit(item)
        finally:
            self._clipboard_change_in_progress = False
            if self._clipboard_change_needs_rerun:
                self._clipboard_change_needs_rerun = False
                self._schedule_clipboard_change()
            self._reevaluate_sensitive_state()

    def _load_sensitive_settings(self) -> None:
        raw = self.db.get_setting("sensitive_keywords") or "[]"
        try:
            data = _json.loads(raw)
            self._sensitive_patterns = [
                s.strip() for s in data if isinstance(s, str) and s.strip()
            ]
        except Exception:
            logger.warning("Failed to parse sensitive_keywords; resetting to empty")
            self._sensitive_patterns = []

        val = self.db.get_setting("sensitive_panel_hidden")
        self._sensitive_panel_hidden = (val != "0") if val is not None else True

        val = self.db.get_setting("sensitive_indicator_enabled")
        self._sensitive_indicator_enabled = (val != "0") if val is not None else True

        val = self.db.get_setting("sensitive_indicator_corner")
        self._sensitive_indicator_corner = (
            val if val in self._SENSITIVE_CORNERS else "bottom-right"
        )

    def reload_sensitive_settings(self) -> None:
        self._load_sensitive_settings()
        self._last_sensitive_active = None
        self._encrypt_existing_sensitive()
        self._reevaluate_sensitive_state()

    def _apply_encryption_flag(self, item) -> None:
        """Mark sensitive text-like items so they are encrypted at rest."""
        should = (
            item.content_type in self._SENSITIVE_TEXT_TYPES
            and self._is_sensitive(item.content or "")
        )
        if should and not crypto.is_available():
            logger.warning(
                "Sensitive clipboard item could not be encrypted "
                "(crypto unavailable); storing without encryption."
            )
            item.encrypted = False
            return
        item.encrypted = should

    def _encrypt_existing_sensitive(self) -> None:
        """Encrypt any pre-existing plaintext rows that now match keywords."""
        if not self._sensitive_patterns or not crypto.is_available():
            return
        for item in self.items:
            if (
                not item.encrypted
                and item.content_type in self._SENSITIVE_TEXT_TYPES
                and self._is_sensitive(item.content or "")
            ):
                item.encrypted = True
                try:
                    self._update_in_db(item)
                except Exception:
                    logger.exception("Failed to encrypt existing sensitive item")
                    item.encrypted = False

    def save_sensitive_settings(
        self,
        keywords: list[str],
        panel_hidden: bool,
        indicator_enabled: bool,
        indicator_corner: str,
    ) -> None:
        cleaned = [s.strip() for s in keywords if isinstance(s, str) and s.strip()]
        self.db.set_setting("sensitive_keywords", _json.dumps(cleaned, ensure_ascii=False))
        self.db.set_setting("sensitive_panel_hidden", "1" if panel_hidden else "0")
        self.db.set_setting(
            "sensitive_indicator_enabled", "1" if indicator_enabled else "0"
        )
        corner = (
            indicator_corner
            if indicator_corner in self._SENSITIVE_CORNERS
            else "bottom-right"
        )
        self.db.set_setting("sensitive_indicator_corner", corner)
        self.reload_sensitive_settings()

    # Optional UI modules that can be turned off ("module trimming").
    FEATURES = ("calculator", "mfa", "favorites")
    # The developer-conversion panel ("calculator") is off by default: macOS
    # Spotlight already covers arithmetic, and it is the heaviest module. Power
    # users can re-enable it in settings.
    _FEATURE_DEFAULTS = {"calculator": False, "mfa": True, "favorites": True}

    def is_feature_enabled(self, name: str) -> bool:
        """Whether an optional UI module is enabled."""
        val = self.db.get_setting(f"feature_{name}")
        if val is None:
            return self._FEATURE_DEFAULTS.get(name, True)
        return val != "0"

    def set_feature_enabled(self, name: str, enabled: bool) -> None:
        if name not in self.FEATURES:
            return
        self.db.set_setting(f"feature_{name}", "1" if enabled else "0")

    def _load_paste_on_enter_setting(self) -> None:
        val = self.db.get_setting("paste_on_enter")
        self._paste_on_enter = (val != "0") if val is not None else True
        val = self.db.get_setting("shift_enter_plain")
        self._shift_enter_plain = (val != "0") if val is not None else True

    def set_paste_on_enter(self, enabled: bool) -> None:
        self._paste_on_enter = bool(enabled)
        self.db.set_setting("paste_on_enter", "1" if self._paste_on_enter else "0")

    def set_shift_enter_plain(self, enabled: bool) -> None:
        self._shift_enter_plain = bool(enabled)
        self.db.set_setting(
            "shift_enter_plain", "1" if self._shift_enter_plain else "0"
        )

    def _load_window_pinned_setting(self) -> None:
        val = self.db.get_setting("window_pinned")
        self._window_pinned = (val != "0") if val is not None else True

    def set_window_pinned(self, pinned: bool) -> None:
        self._window_pinned = bool(pinned)
        self.db.set_setting("window_pinned", "1" if self._window_pinned else "0")

    @property
    def window_pinned(self) -> bool:
        return self._window_pinned

    @property
    def paste_on_enter(self) -> bool:
        return self._paste_on_enter

    @property
    def shift_enter_plain(self) -> bool:
        return self._shift_enter_plain

    @property
    def sensitive_keywords(self) -> list[str]:
        return list(self._sensitive_patterns)

    @property
    def sensitive_panel_hidden(self) -> bool:
        return self._sensitive_panel_hidden

    @property
    def sensitive_indicator_enabled(self) -> bool:
        return self._sensitive_indicator_enabled

    @property
    def sensitive_indicator_corner(self) -> str:
        return self._sensitive_indicator_corner

    def _is_sensitive(self, text: Optional[str]) -> bool:
        if not text or not self._sensitive_patterns:
            return False
        lo = text.lower()
        for pat in self._sensitive_patterns:
            if pat.lower() in lo:
                return True
        return False

    def is_panel_hidden(self, item) -> bool:
        if not self._sensitive_panel_hidden:
            return False
        if item.content_type not in self._SENSITIVE_TEXT_TYPES:
            return False
        return self._is_sensitive(item.content or "")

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

    @staticmethod
    def _hash_content(content: Optional[str]) -> str:
        return hashlib.sha256((content or "").encode("utf-8")).hexdigest()

    def _effective_hash(self, item) -> Optional[str]:
        """Hash usable for dedup, even for legacy rows without a stored hash.

        Image items hold no in-memory content, so they can only be matched via a
        previously stored hash; legacy images (hash unset) simply won't dedup.
        """
        if item.content_hash:
            return item.content_hash
        if item.content_type == "image":
            return None
        return self._hash_content(item.content)

    def get_image_payload(self, item_id) -> Optional[str]:
        """Lazily fetch an image item's payload string from the blob table."""
        return self.db.get_image_payload(item_id)

    def _load_from_db(self):
        """Load the most recent page of clipboard history into memory.

        Only up to ``max_items`` rows are loaded; older history stays on disk and
        can be pulled in on demand via :meth:`load_more`. This keeps startup cheap
        even when the database holds a very large history.
        """
        self.items = self.db.load_items(limit=self.max_items)
        self.favorite_items = self.db.load_favorites()

    def load_more(self, count: Optional[int] = None) -> int:
        """Append the next page of older history; returns how many were added."""
        count = count or self.max_items
        existing_ids = {it.id for it in self.items}
        more = self.db.load_items(limit=count, offset=len(self.items))
        added = [it for it in more if it.id not in existing_ids]
        self.items.extend(added)
        return len(added)

    def has_more_items(self) -> bool:
        """Whether more history exists on disk than is currently loaded."""
        try:
            return self.db.count_items() > len(self.items)
        except Exception:
            logger.exception("Failed to count clipboard items")
            return False

    def _save_to_db(self, item):
        """保存新的剪贴板内容到数据库"""
        return self.db.save_item(item)

    def _update_in_db(self, item):
        """更新数据库中的剪贴板内容"""
        self.db.update_item(item)

    def _remove_from_db(self, item_id):
        """从数据库中删除剪贴板内容"""
        self.db.remove_item(item_id)

    def _trim_items_to_limit(self) -> None:
        while len(self.items) > self.max_items:
            removable_index = None
            for index in range(len(self.items) - 1, -1, -1):
                if not self.items[index].pinned:
                    removable_index = index
                    break

            if removable_index is None:
                return

            removable_item = self.items.pop(removable_index)
            self._remove_from_db(removable_item.id)

    def set_max_items(self, max_items: int) -> None:
        self.max_items = max_items
        self._trim_items_to_limit()

    def search(self, query, tags=None):
        results = []
        for item in self.items:
            content = item.content.lower()
            if query.lower() in content:
                if tags:
                    if any(tag in item.tags for tag in tags):
                        results.append(item)
                else:
                    results.append(item)
        return results

    def pin_item(self, item_id):
        for item in self.items:
            if item.id == item_id:
                item.pinned = True
                self._update_in_db(item)
                break

    def touch_item(self, item_id: int) -> Optional[ClipboardItem]:
        for index, item in enumerate(self.items):
            if item.id != item_id:
                continue

            item.timestamp = datetime.now()
            self._update_in_db(item)

            self.items.pop(index)
            pinned_count = sum(1 for current in self.items if current.pinned)
            if item.pinned:
                self.items.insert(0, item)
            else:
                self.items.insert(pinned_count, item)
            return item
        return None

    def add_favorite(self, item_id, tag):
        """添加收藏项"""
        if not tag or len(tag) > 20:
            return
        self.db.save_favorite(item_id, tag)
        self._load_from_db()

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
        self.db.remove_favorite(item_id)
        # 更新内存中的数据
        self._load_from_db()

    def update_favorite_tag(self, item_id, new_tag):
        """更新收藏标签
        Args:
            item_id: 要更新的项目ID
            new_tag: 新的标签内容
        """
        self.db.update_favorite_tag_by_id(item_id, new_tag)
        self._load_from_db()

    def add_mfa_code(self, name, secret, issuer):
        self.db.add_code(name, secret, issuer)
