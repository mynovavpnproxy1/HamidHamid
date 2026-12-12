"""Unit tests for the standalone device authentication helper `clinet_auth`.

The module is not currently imported by `app.main`, but it defines a complete
SQLite-backed device workflow. It reads `JWT_SECRET`, `DATABASE_PATH` and
`CLIENT_TOKEN_TTL_MINUTES` from the environment at import time, so each test
reloads the module with an isolated environment and temporary database.
"""

from __future__ import annotations

import importlib
import sqlite3

import pytest
from fastapi import HTTPException
from jose import jwt
from pydantic import ValidationError

JWT_SECRET = "a-test-secret-that-is-long-enough-for-hmac-signing"


@pytest.fixture()
def clinet_auth(tmp_path, monkeypatch):
    monkeypatch.setenv("JWT_SECRET", JWT_SECRET)
    monkeypatch.setenv("DATABASE_PATH", str(tmp_path / "client-devices.sqlite3"))
    monkeypatch.setenv("CLIENT_TOKEN_TTL_MINUTES", "45")
    module = importlib.import_module("app.clinet_auth")
    module = importlib.reload(module)
    module.initialize_client_table()
    yield module
    monkeypatch.delenv("JWT_SECRET", raising=False)
    monkeypatch.delenv("DATABASE_PATH", raising=False)
    monkeypatch.delenv("CLIENT_TOKEN_TTL_MINUTES", raising=False)


def test_register_payload_requires_sixty_four_lowercase_hex_chars(clinet_auth):
    for device_id in ("a" * 63, "a" * 65, "A" * 64, "z" * 64, ""):
        with pytest.raises(ValidationError):
            clinet_auth.RegisterClientPayload(device_id=device_id)
    payload = clinet_auth.RegisterClientPayload(device_id="a" * 64)
    assert payload.device_id == "a" * 64


def test_open_database_requires_configured_path(clinet_auth, monkeypatch):
    monkeypatch.setattr(clinet_auth, "DB_PATH", "")
    with pytest.raises(RuntimeError, match="DATABASE_PATH is not configured"):
        clinet_auth.open_database()


def test_register_or_update_device_first_registration(clinet_auth):
    assert clinet_auth.register_or_update_device("a" * 64) is True

    with clinet_auth.open_database() as conn:
        row = conn.execute(
            "SELECT first_seen_at, last_seen_at, enabled FROM client_devices WHERE device_id = ?",
            ("a" * 64,),
        ).fetchone()
    assert row is not None
    assert bool(row["enabled"]) is True


def test_register_or_update_device_refreshes_last_seen(clinet_auth):
    device_id = "b" * 64
    clinet_auth.register_or_update_device(device_id)

    with clinet_auth.open_database() as conn:
        before = conn.execute(
            "SELECT last_seen_at FROM client_devices WHERE device_id = ?",
            (device_id,),
        ).fetchone()["last_seen_at"]

    assert clinet_auth.register_or_update_device(device_id) is True

    with clinet_auth.open_database() as conn:
        after = conn.execute(
            "SELECT last_seen_at FROM client_devices WHERE device_id = ?",
            (device_id,),
        ).fetchone()["last_seen_at"]
    assert after >= before


def test_register_or_update_device_rejects_disabled_devices(clinet_auth):
    device_id = "c" * 64
    clinet_auth.register_or_update_device(device_id)

    with clinet_auth.open_database() as conn:
        conn.execute(
            "UPDATE client_devices SET enabled = 0 WHERE device_id = ?",
            (device_id,),
        )

    assert clinet_auth.register_or_update_device(device_id) is False


def test_create_client_token_requires_a_long_secret(tmp_path, monkeypatch):
    monkeypatch.setenv("JWT_SECRET", "short")
    monkeypatch.setenv("DATABASE_PATH", str(tmp_path / "unused.sqlite3"))
    monkeypatch.setenv("CLIENT_TOKEN_TTL_MINUTES", "30")
    module = importlib.reload(importlib.import_module("app.clinet_auth"))
    with pytest.raises(RuntimeError, match="JWT_SECRET"):
        module.create_client_token("a" * 64)


def test_create_client_token_payload_and_expiry(clinet_auth):
    device_id = "d" * 64
    token = clinet_auth.create_client_token(device_id)

    claims = jwt.decode(
        token["access_token"],
        JWT_SECRET,
        algorithms=["HS256"],
        issuer="nova-vpn-api",
    )
    assert claims["sub"] == device_id
    assert claims["scope"] == "client"
    assert token["token_type"] == "bearer"
    assert token["expires_in"] == 45 * 60


def test_require_client_token_rejects_missing_or_malformed_header(clinet_auth):
    with pytest.raises(HTTPException) as missing:
        clinet_auth.require_client_token(authorization=None)
    assert missing.value.status_code == 401

    with pytest.raises(HTTPException) as malformed:
        clinet_auth.require_client_token(authorization="Basic abc")
    assert malformed.value.status_code == 401

    with pytest.raises(HTTPException) as garbage:
        clinet_auth.require_client_token(authorization="Bearer not-a-token")
    assert garbage.value.status_code == 401


def test_require_client_token_rejects_wrong_scope(clinet_auth):
    device_id = "e" * 64
    clinet_auth.register_or_update_device(device_id)

    admin_token = jwt.encode(
        {
            "sub": device_id,
            "scope": "admin",
            "iss": "nova-vpn-api",
            "iat": clinet_auth.datetime.now(clinet_auth.timezone.utc),
            "exp": clinet_auth.datetime.now(clinet_auth.timezone.utc)
            + clinet_auth.timedelta(minutes=5),
        },
        JWT_SECRET,
        algorithm="HS256",
    )
    with pytest.raises(HTTPException) as exc_info:
        clinet_auth.require_client_token(authorization=f"Bearer {admin_token}")
    assert exc_info.value.status_code == 403
    assert exc_info.value.detail == "Insufficient privileges"


def test_require_client_token_rejects_malformed_identity(clinet_auth):
    clinet_auth.register_or_update_device("a" * 64)

    bad_identity = jwt.encode(
        {
            "sub": "too-short",
            "scope": "client",
            "iss": "nova-vpn-api",
            "iat": clinet_auth.datetime.now(clinet_auth.timezone.utc),
            "exp": clinet_auth.datetime.now(clinet_auth.timezone.utc)
            + clinet_auth.timedelta(minutes=5),
        },
        JWT_SECRET,
        algorithm="HS256",
    )
    with pytest.raises(HTTPException) as exc_info:
        clinet_auth.require_client_token(authorization=f"Bearer {bad_identity}")
    assert exc_info.value.status_code == 401
    assert exc_info.value.detail == "Invalid device identity"


def test_require_client_token_rejects_disabled_and_unknown_devices(clinet_auth):
    device_id = "f" * 64
    clinet_auth.register_or_update_device(device_id)
    token = clinet_auth.create_client_token(device_id)["access_token"]

    # Disabled device: token signature is valid but the account is off.
    with clinet_auth.open_database() as conn:
        conn.execute(
            "UPDATE client_devices SET enabled = 0 WHERE device_id = ?",
            (device_id,),
        )
    with pytest.raises(HTTPException) as exc_info:
        clinet_auth.require_client_token(authorization=f"Bearer {token}")
    assert exc_info.value.status_code == 403
    assert exc_info.value.detail == "Device is disabled"

    # Unknown device: signed token but never registered in the database.
    unknown_token = clinet_auth.create_client_token("0" * 64)["access_token"]
    with pytest.raises(HTTPException) as exc_info:
        clinet_auth.require_client_token(authorization=f"Bearer {unknown_token}")
    assert exc_info.value.status_code == 403


def test_require_client_token_returns_claims_for_enabled_devices(clinet_auth):
    device_id = "9" * 64
    clinet_auth.register_or_update_device(device_id)
    token = clinet_auth.create_client_token(device_id)["access_token"]

    claims = clinet_auth.require_client_token(authorization=f"Bearer {token}")
    assert claims["sub"] == device_id
    assert claims["scope"] == "client"


def test_client_table_migration_is_idempotent(clinet_auth):
    clinet_auth.initialize_client_table()
    clinet_auth.initialize_client_table()

    with clinet_auth.open_database() as conn:
        indexes = conn.execute(
            "SELECT name FROM sqlite_master WHERE type = 'index' AND name = ?",
            ("idx_client_devices_enabled",),
        ).fetchall()
    assert len(indexes) == 1