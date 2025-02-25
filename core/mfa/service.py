import pyotp

from .models import db, TwoFactorSecret


class MFAService:
    @staticmethod
    def get_all_codes():
        secrets = TwoFactorSecret.query.all()
        codes = []
        for secret in secrets:
            totp = pyotp.TOTP(secret.secret)
            codes.append({
                **secret.to_dict(),
                'code': totp.now()
            })
        return codes

    @staticmethod
    def add_secret(name, secret, issuer=None):
        secret = TwoFactorSecret(
            name=name,
            secret=secret,
            issuer=issuer
        )
        db.session.add(secret)
        db.session.commit()
        return secret

    @staticmethod
    def delete_secret(secret_id):
        secret = TwoFactorSecret.query.get_or_404(secret_id)
        db.session.delete(secret)
        db.session.commit()
