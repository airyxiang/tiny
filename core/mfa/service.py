from core.database.db import DB

db = DB()


class MFAService:
    @staticmethod
    def get_all_codes():
        return db.load_codes()

    @staticmethod
    def add_secret(name, secret, issuer=None):
        db.add_code(name, secret, issuer)
        codes = db.load_codes(name=name, issuer=issuer)
        return codes[0] if codes else None

    @staticmethod
    def delete_secret(code_id):
        codes = db.load_codes(code_id=code_id)
        if not codes:
            return
        db.remove_code(code_id)
