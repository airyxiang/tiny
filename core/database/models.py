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

    def __init__(self, id=None, content=None, content_type=None, timestamp=None, tags=None, pinned=False):
        self.id = id
        self.content = content
        self.content_type = content_type  # text/image
        self.timestamp = timestamp if timestamp is not None else datetime.now()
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


# Same struct as clipboard item
@dataclass
class FavoriteItem:
    id: int
    content: str
    content_type: str
    timestamp: datetime
    tags: List[str]
    pinned: bool

    def __init__(self, id=None, content=None, content_type=None, timestamp=None, tags=None, pinned=False):
        self.id = id
        self.content = content
        self.content_type = content_type  # text/image
        self.timestamp = timestamp if timestamp is not None else datetime.now()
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
