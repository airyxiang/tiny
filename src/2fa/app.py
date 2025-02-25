from flask import Flask, jsonify, request
import pyotp
from models import db, TwoFactorSecret

app = Flask(__name__)
app.config['SQLALCHEMY_DATABASE_URI'] = 'sqlite:///2fa.db'
app.config['SQLALCHEMY_TRACK_MODIFICATIONS'] = False

db.init_app(app)


@app.route('/api/2fa/codes', methods=['GET'])
def get_codes():
    secrets = TwoFactorSecret.query.all()
    codes = []
    for secret in secrets:
        totp = pyotp.TOTP(secret.secret)
        codes.append({
            **secret.to_dict(),
            'code': totp.now()
        })
    return jsonify(codes)


@app.route('/api/2fa/secrets', methods=['POST'])
def add_secret():
    data = request.json
    secret = TwoFactorSecret(
        name=data['name'],
        secret=data['secret'],
        issuer=data.get('issuer')
    )
    db.session.add(secret)
    db.session.commit()
    return jsonify(secret.to_dict()), 201


@app.route('/api/2fa/secrets/<int:secret_id>', methods=['DELETE'])
def delete_secret(secret_id):
    secret = TwoFactorSecret.query.get_or_404(secret_id)
    db.session.delete(secret)
    db.session.commit()
    return '', 204


if __name__ == '__main__':
    with app.app_context():
        db.create_all()
    app.run(debug=True)
