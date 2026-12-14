"""MFA application service."""

from typing import Optional

from core.database.models import TwoFactorSecret
from core.repositories.contracts import MFARepository


class MFAService:
    def __init__(self, repository: MFARepository):
        self.repository = repository

    def get_all_codes(self) -> list[TwoFactorSecret]:
        return self.repository.load()

    def add_secret(
        self,
        name: str,
        secret: str,
        issuer: Optional[str] = None,
    ) -> Optional[TwoFactorSecret]:
        self.repository.add(name, secret, issuer)
        codes = self.repository.load(name=name, issuer=issuer)
        return codes[0] if codes else None

    def delete_secret(self, code_id: int) -> None:
        codes = self.repository.load(code_id=code_id)
        if not codes:
            return
        self.repository.remove(code_id)
