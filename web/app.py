import pyotp
from flask import Flask, jsonify, request

from core.mfa.service import MFAService

app = Flask(__name__)


# app.config['SQLALCHEMY_DATABASE_URI'] = 'sqlite:///2fa.db'
# app.config['SQLALCHEMY_TRACK_MODIFICATIONS'] = False


# db.init_app(app)


@app.route('/api/mfa/codes', methods=['GET'])
def get_codes():
    secrets = MFAService.get_all_codes()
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
    secret = MFAService.add_secret(
        name=data['name'],
        secret=data['secret'],
        issuer=data.get('issuer')
    )
    return jsonify(secret.to_dict()), 201


@app.route('/api/2fa/secrets/<int:secret_id>', methods=['DELETE'])
def delete_secret(secret_id):
    MFAService.delete_secret(secret_id)
    return '', 204


if __name__ == '__main__':
    app.run(debug=True)
