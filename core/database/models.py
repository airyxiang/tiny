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

    def __init__(self, content, content_type, tags=None, pinned=False):
        self.id = None
        self.content = content
        self.content_type = content_type  # text/image
        self.timestamp = datetime.now()
        self.tags = tags or []
        self.pinned = pinned

    def to_dict(self):
        return {
            'id': self.id,
            'content': self.content,
            'content_type': self.content_type,
            'timestamp': self.timestamp.isoformat(),
            'tags': self.tags,
            'pinned': self.pinned
        }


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
