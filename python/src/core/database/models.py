from dataclasses import dataclass
from datetime import datetime
from typing import List, Optional

import pyotp


@dataclass
class ClipboardItem:
    id: int
    content: str
    content_type: str
    timestamp: datetime
    tags: List[str]
    pinned: bool
    encrypted: bool
    content_hash: Optional[str]

    def __init__(self, id=None, content=None, content_type=None, timestamp=None,
                 tags=None, pinned=False, encrypted=False, content_hash=None):
        self.id = id
        self.content = content
        self.content_type = content_type  # text/image
        self.timestamp = timestamp if timestamp is not None else datetime.now()
        self.tags = tags or []
        self.pinned = pinned
        # In-memory content is always plaintext; this flag records whether the
        # content must be encrypted when persisted (sensitive-hit items).
        self.encrypted = encrypted
        # Hash of the original content; lets us dedup images without keeping
        # their (lazily-loaded) payload in memory.
        self.content_hash = content_hash

    def to_dict(self):
        return {
            'id': self.id,
            'content': self.content,
            'content_type': self.content_type,
            'timestamp': self.timestamp.isoformat(),
            'tags': self.tags,
            'pinned': self.pinned,
            'encrypted': self.encrypted,
            'content_hash': self.content_hash
        }


@dataclass(frozen=True)
class ImageTextExtraction:
    content_hash: str
    text: str
    engine: str
    engine_version: str
    updated_at: datetime


@dataclass
class TwoFactorSecret:
    id: int
    name: str
    secret: str
    issuer: Optional[str]

    @property
    def code(self) -> str:
        totp = pyotp.TOTP(self.secret)
        return totp.now()
