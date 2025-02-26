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
