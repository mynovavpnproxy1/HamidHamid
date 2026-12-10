"""Unit and API tests for device registration, approval and protected profile delivery.

Profile_delivery installs the client device workflow:
new devices are saved as disabled until an administrator approves them, and raw
server configurations are released only to approved devices holding a valid
short-lived client token.
"""

from __future__ import annotations

from datetime import datetime, timedelta, timezone

import pytest
from fastapi.testclient import TestClient
from jose import jwt

from app import main
from app.Profile_delivery import CLIENT_AUDIENCE
from app import main as main_module

JWT_SECRET = "a-test-secret-that-is-long-enough-for-hmac-signing"


@pytest.fixture()
def client(tmp_path, monkeypatch):
    monkeypatch.setattr(main, "DB_PATH", str(tmp_path / "profile-test.sqlite3"))
    monkeypatch.setattr(main, "ADMIN_USERNAME", "owner")
    monkeypatch.setattr(main, "ADMIN_PASSWORD", "correct-horse-battery-staple")
    monkeypatch.setattr(main, "JWT_SECRET", JWT_SECRET)
    monkeypatch.setattr(main, "TOKEN_TTL_MINUTES", 30)
    main._login_attempts.clear()
    with TestClient(main.app) as test_client:
        yield test_client


def admin_headers(client: TestClient) -> dict[str, str]:
    response = client.post("/api/v1/admin/login", json={
        "username": "owner",
        "password": "correct-horse-battery-staple",
    })
    assert response.status_code == 200
    return {"Authorization": f"Bearer {response.json()['access_token']}"}


def approved_client_token(client: TestClient, device_id: str) -> str:
    """Register, approve through the admin API, then return a client token."""
    headers = admin_headers(client)
    pending = client.post("/api/v1/client/register", json={"device_id": device_id})
    assert pending.status_code == 403
    approved = client.put(
        f"/api/v1/admin/devices/{device_id}",
        headers=headers,
        json={"enabled": True},
    )
    assert approved.status_code == 200
    registered = client.post("/api/v1/client/register", json={"device_id": device_id})
    assert registered.status_code == 200
    return registered.json()["access_token"]


def forge_client_token(
    device_id: str = "a" * 64,
    *,
    scope: str = "client",
    expired: bool = False,
) -> str:
    """Sign a client-audience token with the secret captured at app import."""
    now = datetime.now(timezone.utc)
    if expired:
        now = now - timedelta(minutes=60)
    return jwt.encode(
        {
            "sub": device_id,
            "scope": scope,
            "iss": main_module.TOKEN_ISSUER,
            "aud": CLIENT_AUDIENCE,
            "iat": now,
            "exp": now + timedelta(minutes=30),
        },
        "",
        algorithm="HS256",
    )


def test_register_rejects_malformed_device_ids(client):
    invalid_ids = (
        "a" * 63,          # too short
        "a" * 65,          # too long
        "A" * 64,          # uppercase hex not allowed
        "g" * 64,          # not hex
        "",
    )
    for device_id in invalid_ids:
        response = client.post("/api/v1/client/register", json={"device_id": device_id})
        assert response.status_code == 422, device_id


def test_pending_device_is_persisted_before_the_403(client):
    headers = admin_headers(client)
    device_id = "f" * 64
    pending = client.post("/api/v1/client/register", json={"device_id": device_id})
    assert pending.status_code == 403
    assert pending.headers["cache-control"] == "no-store"

    # The rejected device must still be stored so the admin can approve it.
    devices = client.get("/api/v1/admin/devices", headers=headers).json()["devices"]
    match = [item for item in devices if item["device_id"] == device_id]
    assert match and match[0]["enabled"] is False


def test_approved_device_re_registration_updates_last_seen(client):
    headers = admin_headers(client)
    device_id = "5" * 64

    client.post("/api/v1/client/register", json={"device_id": device_id})
    client.put(
        f"/api/v1/admin/devices/{device_id}",
        headers=headers,
        json={"enabled": True},
    )

    first = client.post("/api/v1/client/register", json={"device_id": device_id})
    assert first.status_code == 200
    first_seen = client.get("/api/v1/admin/devices", headers=headers).json()["devices"]
    first_seen = [d for d in first_seen if d["device_id"] == device_id][0]

    second = client.post("/api/v1/client/register", json={"device_id": device_id})
    assert second.status_code == 200
    second_seen = client.get("/api/v1/admin/devices", headers=headers).json()["devices"]
    second_seen = [d for d in second_seen if d["device_id"] == device_id][0]
    assert second_seen["last_seen_at"] >= first_seen["last_seen_at"]


def test_client_token_claims_are_well_formed(client):
    token = approved_client_token(client, "b" * 64)
    claims = jwt.decode(
        token,
        "",
        algorithms=["HS256"],
        audience=CLIENT_AUDIENCE,
        issuer=main_module.TOKEN_ISSUER,
    )
    assert claims["sub"] == "b" * 64
    assert claims["scope"] == "client"


def test_config_rejects_missing_and_garbage_tokens(client):
    approved_client_token(client, "1" * 64)

    missing = client.get("/api/v1/servers/abc/config")
    assert missing.status_code == 401
    assert missing.headers["www-authenticate"] == "Bearer"

    malformed = client.get(
        "/api/v1/servers/abc/config",
        headers={"Authorization": "not-a-bearer-header"},
    )
    assert malformed.status_code == 401

    garbage = client.get(
        "/api/v1/servers/abc/config",
        headers={"Authorization": "Bearer garbage.token.value"},
    )
    assert garbage.status_code == 401


def test_config_rejects_wrong_scope_and_malformed_identity(client):
    token = approved_client_token(client, "2" * 64)

    admin_scope = forge_client_token(scope="admin")
    response = client.get(
        "/api/v1/servers/abc/config",
        headers={"Authorization": f"Bearer {admin_scope}"},
    )
    assert response.status_code == 403
    assert response.json()["detail"] == "Client permission required"

    bad_identity = forge_client_token(device_id="too-short")
    response = client.get(
        "/api/v1/servers/abc/config",
        headers={"Authorization": f"Bearer {bad_identity}"},
    )
    assert response.status_code == 401
    assert response.json()["detail"] == "Invalid device identity"


def test_config_rejects_expired_client_token(client):
    expired = forge_client_token(expired=True)
    response = client.get(
        "/api/v1/servers/abc/config",
        headers={"Authorization": f"Bearer {expired}"},
    )
    assert response.status_code == 401
    assert response.json()["detail"] == "Invalid or expired client token"


def test_config_fails_closed_for_unknown_and_disabled_devices(client):
    headers = admin_headers(client)
    created = client.post(
        "/api/v1/admin/servers",
        headers=headers,
        json={
            "name": "Managed server",
            "protocol": "VLESS",
            "country_code": None,
            "country_name_fa": None,
            "country_name_en": None,
            "location_verified": False,
            "enabled": True,
            "config": "vless://example-profile",
        },
    )
    server_id = created.json()["id"]

    # A properly signed token for a device unknown to the database is rejected.
    unknown = forge_client_token(device_id="e" * 64)
    response = client.get(
        f"/api/v1/servers/{server_id}/config",
        headers={"Authorization": f"Bearer {unknown}"},
    )
    assert response.status_code == 403
    assert response.json()["detail"] == "Device is not approved"

    # Revoking an approved device must immediately revoke profile access.
    device_id = "3" * 64
    token = approved_client_token(client, device_id)
    revoked = client.put(
        f"/api/v1/admin/devices/{device_id}",
        headers=headers,
        json={"enabled": False},
    )
    assert revoked.status_code == 200
    response = client.get(
        f"/api/v1/servers/{server_id}/config",
        headers={"Authorization": f"Bearer {token}"},
    )
    assert response.status_code == 403


def test_config_returns_404_for_missing_or_disabled_server(client):
    device_id = "4" * 64
    token = approved_client_token(client, device_id)

    missing = client.get(
        "/api/v1/servers/no-such-server/config",
        headers={"Authorization": f"Bearer {token}"},
    )
    assert missing.status_code == 404
    assert missing.json()["detail"] == "Server not found or disabled"


def test_admin_device_routes_validate_device_ids_and_missing_devices(client):
    headers = admin_headers(client)

    for method in ("put", "delete"):
        invalid = getattr(client, method)(
            "/api/v1/admin/devices/not-a-device-id",
            headers=headers,
            **({"json": {"enabled": True}} if method == "put" else {}),
        )
        assert invalid.status_code == 422

    valid_but_missing = "9" * 64
    not_found_put = client.put(
        f"/api/v1/admin/devices/{valid_but_missing}",
        headers=headers,
        json={"enabled": True},
    )
    assert not_found_put.status_code == 404
    assert not_found_put.json()["detail"] == "Device not found"

    not_found_delete = client.delete(
        f"/api/v1/admin/devices/{valid_but_missing}",
        headers=headers,
    )
    assert not_found_delete.status_code == 404
    assert not_found_delete.json()["detail"] == "Device not found"


def test_admin_device_routes_require_admin_auth(client):
    device_id = "a" * 64
    assert client.get("/api/v1/admin/devices").status_code == 401
    assert client.put(
        f"/api/v1/admin/devices/{device_id}",
        json={"enabled": True},
    ).status_code == 401
    assert client.delete(
        f"/api/v1/admin/devices/{device_id}",
    ).status_code == 401