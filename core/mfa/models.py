from flask_sqlalchemy import SQLAlchemy

db = SQLAlchemy()


class TwoFactorSecret(db.Model):
    id = db.Column(db.Integer, primary_key=True)
    name = db.Column(db.String(100), nullable=False)
    secret = db.Column(db.String(100), nullable=False)
    issuer = db.Column(db.String(100))

    def to_dict(self):
        return {
            'id': self.id,
            'name': self.name,
            'secret': self.secret,
            'issuer': self.issuer
        }
