"""
Lambda authorizer for the /admin/* routes (HTTP API, payload format 2.0,
simple responses).

The caller must send:  Authorization: Bearer <admin token>
The expected token lives in Secrets Manager (ADMIN_TOKEN_SECRET_ARN) and is
never shipped to the browser or committed to git.
"""
import hmac
import os

import boto3

secrets_client = boto3.client("secretsmanager")
_cached_token = None


def _expected_token():
    global _cached_token
    if _cached_token is None:
        resp = secrets_client.get_secret_value(SecretId=os.environ["ADMIN_TOKEN_SECRET_ARN"])
        _cached_token = resp["SecretString"].strip()
    return _cached_token


def lambda_handler(event, context):
    headers = {k.lower(): v for k, v in (event.get("headers") or {}).items()}
    auth = headers.get("authorization", "")

    if not auth.lower().startswith("bearer "):
        return {"isAuthorized": False}

    supplied = auth[7:].strip()
    # Constant-time comparison so the token can't be guessed via timing
    ok = bool(supplied) and hmac.compare_digest(supplied.encode(), _expected_token().encode())
    return {"isAuthorized": ok}
