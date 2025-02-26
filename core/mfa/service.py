from core.database.db import DB
from core.database.models import TwoFactorSecret

db = DB()


class MFAService:

    @staticmethod
    def get_all_codes():
        secrets = db.load_codes()
        return secrets

    @staticmethod
    def add_secret(name, secret, issuer=None):
        secret = TwoFactorSecret(
            name=name,
            secret=secret,
            issuer=issuer
        )
        db.save_code(secret)
        return secret

    @staticmethod
    def delete_secret(code_id):
        secret = db.load_codes(code_id)
        if secret is None:
            return
        db.remove_code(code_id)
