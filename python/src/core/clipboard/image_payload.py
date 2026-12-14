import base64
import logging
from typing import Optional

from PyQt6.QtCore import QBuffer, QIODevice
from PyQt6.QtGui import QImage, QPixmap

logger = logging.getLogger(__name__)

RAW_RGBA_IMAGE_PREFIX = "rawrgba:"


def encode_raw_rgba_image_payload(image: QImage) -> Optional[str]:
    if image is None or image.isNull():
        return None

    try:
        rgba_image = image.convertToFormat(QImage.Format.Format_RGBA8888)
        width = rgba_image.width()
        height = rgba_image.height()
        bytes_per_line = rgba_image.bytesPerLine()
        if width <= 0 or height <= 0 or bytes_per_line <= 0:
            return None

        byte_count = bytes_per_line * height
        bits = rgba_image.bits()
        raw = bytes(bits.asstring(byte_count))
        if len(raw) != byte_count:
            return None

        encoded = base64.b64encode(raw).decode("ascii")
        return (
            f"{RAW_RGBA_IMAGE_PREFIX}{width}:{height}:{bytes_per_line}:{encoded}"
        )
    except Exception:
        logger.exception("Failed to encode raw RGBA clipboard image payload")
        return None


def decode_image_payload_to_pixmap(content: str) -> Optional[QPixmap]:
    if not content:
        return None

    if content.startswith(RAW_RGBA_IMAGE_PREFIX):
        return _decode_raw_rgba_payload_to_pixmap(content)

    try:
        raw = base64.b64decode(content)
    except Exception:
        logger.exception("Failed to decode base64 clipboard image payload")
        return None

    pixmap = QPixmap()
    if not pixmap.loadFromData(raw):
        return None
    return pixmap


def pixmap_to_png_bytes(pixmap: QPixmap) -> Optional[bytes]:
    if pixmap is None or pixmap.isNull():
        return None

    buffer = QBuffer()
    if not buffer.open(QIODevice.OpenModeFlag.WriteOnly):
        return None
    try:
        if not pixmap.save(buffer, "PNG"):
            return None
        return bytes(buffer.data())
    finally:
        buffer.close()


def _decode_raw_rgba_payload_to_pixmap(content: str) -> Optional[QPixmap]:
    payload = content[len(RAW_RGBA_IMAGE_PREFIX):]
    parts = payload.split(":", 3)
    if len(parts) != 4:
        return None

    width_text, height_text, bytes_per_line_text, encoded_raw = parts
    try:
        width = int(width_text)
        height = int(height_text)
        bytes_per_line = int(bytes_per_line_text)
    except ValueError:
        return None

    if width <= 0 or height <= 0 or bytes_per_line <= 0:
        return None

    try:
        raw = base64.b64decode(encoded_raw)
    except Exception:
        logger.exception("Failed to decode raw RGBA clipboard image payload")
        return None

    expected_size = bytes_per_line * height
    if len(raw) != expected_size:
        return None

    image = QImage(
        raw,
        width,
        height,
        bytes_per_line,
        QImage.Format.Format_RGBA8888,
    )
    if image.isNull():
        return None

    return QPixmap.fromImage(image.copy())
