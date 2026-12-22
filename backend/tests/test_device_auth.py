"""Unit tests for the standalone JWT helper `device_auth`.

Like `clinet_auth`, this module is not imported by `app.main`. It reads
`JWT_SECRET` from the environment at import time and provides a token factory
plus a bearer-token dependency for client-scoped claims.
"""

from __future__ import annotations

import importlib

import pytest
from fastapi import HTTPException
from jose import jwt
from pydantic import ValidationError

JWT_SECRET = "a-test-secret-that-is-long-enough-for-hmac-signing"


@pytest.fixture()
def device_auth(monkeypatch):
    monkeypatch.setenv("JWT_SECRET", JWT_SECRET)
    module = importlib.import_module("app.device_auth")
    module = importlib.reload(module)
    yield module
    monkeypatch.delenv("JWT_SECRET", raising=False)


def _claims(module, device_id: str, *, scope: str = "client") -> dict:
    now = module.datetime.now(module.timezone.utc)
    return {
        "sub": device_id,
        "scope": scope,
        "iss": "nova-vpn-api",
        "iat": now,
        "exp": now + module.timedelta(minutes=5),
    }


def test_register_payload_requires_sixty_four_lowercase_hex_chars(device_auth):
    for device_id in ("a" * 63, "a" * 65, "A" * 64, "g" * 64, ""):
        with pytest.raises(ValidationError):
            device_auth.DeviceRegisterPayload(device_id=device_id)
    payload = device_auth.DeviceRegisterPayload(device_id="a" * 64)
    assert payload.device_id == "a" * 64


def test_create_client_token_requires_a_long_secret(monkeypatch, tmp_path):
    monkeypatch.setenv("JWT_SECRET", "short")
    module = importlib.reload(importlib.import_module("app.device_auth"))
    with pytest.raises(RuntimeError, match="JWT_SECRET"):
        module.create_client_token("a" * 64)


def test_create_client_token_payload_and_ttl(device_auth):
    token = device_auth.create_client_token("a" * 64, ttl_minutes=15)
    claims = jwt.decode(
        token["access_token"],
        JWT_SECRET,
        algorithms=["HS256"],
        issuer="nova-vpn-api",
    )
    assert claims["sub"] == "a" * 64
    assert claims["scope"] == "client"
    assert token["token_type"] == "bearer"
    assert token["expires_in"] == 15 * 60


def test_client_claims_rejects_missing_and_malformed_headers(device_auth):
    with pytest.raises(HTTPException) as missing:
        device_auth.client_claims(authorization=None)
    assert missing.value.status_code == 401
    assert missing.value.detail == "Client authentication required"

    with pytest.raises(HTTPException) as malformed:
        device_auth.client_claims(authorization="Token abc")
    assert malformed.value.status_code == 401

    with pytest.raises(HTTPException) as garbage:
        device_auth.client_claims(authorization="Bearer garbage.token.value")
    assert garbage.value.status_code == 401
    assert garbage.value.detail == "Invalid or expired token"


def test_client_claims_rejects_wrong_scope(device_auth):
    token = jwt.encode(
        _claims(device_auth, "a" * 64, scope="admin"),
        JWT_SECRET,
        algorithm="HS256",
    )
    with pytest.raises(HTTPException) as exc_info:
        device_auth.client_claims(authorization=f"Bearer {token}")
    assert exc_info.value.status_code == 403
    assert exc_info.value.detail == "Insufficient privileges"


def test_client_claims_rejects_malformed_identity(device_auth):
    token = jwt.encode(
        _claims(device_auth, "too-short"),
        JWT_SECRET,
        algorithm="HS256",
    )
    with pytest.raises(HTTPException) as exc_info:
        device_auth.client_claims(authorization=f"Bearer {token}")
    assert exc_info.value.status_code == 401
    assert exc_info.value.detail == "Invalid device identity"


def test_client_claims_rejects_expired_token(device_auth):
    now = device_auth.datetime.now(device_auth.timezone.utc)
    expired = jwt.encode(
        {
            "sub": "a" * 64,
            "scope": "client",
            "iss": "nova-vpn-api",
            "iat": now - device_auth.timedelta(hours=2),
            "exp": now - device_auth.timedelta(hours=1),
        },
        JWT_SECRET,
        algorithm="HS256",
    )
    with pytest.raises(HTTPException) as exc_info:
        device_auth.client_claims(authorization=f"Bearer {expired}")
    assert exc_info.value.status_code == 401


def test_client_claims_returns_verified_claims_for_valid_tokens(device_auth):
    device_auth.DeviceRegisterPayload(device_id="a" * 64)
    token = device_auth.create_client_token("a" * 64)["access_token"]
    claims = device_auth.client_claims(authorization=f"Bearer {token}")
    assert claims["sub"] == "a" * 64
    assert claims["scope"] == "client"
    assert claims["iss"] == "nova-vpn-api"