"""Unit and API tests for error handling in `app.main`.

Covers admin token authorization failures, server and announcement CRUD edge
cases (missing records), runtime secret validation, login throttling internals,
the PostgreSQL statement adapter, readiness failures, and the admin dashboard.
"""

from __future__ import annotations

from contextlib import contextmanager
from datetime import datetime, timedelta, timezone

import pytest
from fastapi import HTTPException
from fastapi.testclient import TestClient
from jose import jwt

from app import main


@pytest.fixture()
def client(tmp_path, monkeypatch):
    monkeypatch.setattr(main, "DB_PATH", str(tmp_path / "api-errors.sqlite3"))
    monkeypatch.setattr(main, "ADMIN_USERNAME", "owner")
    monkeypatch.setattr(main, "ADMIN_PASSWORD", "correct-horse-battery-staple")
    monkeypatch.setattr(main, "JWT_SECRET", "a-test-secret-that-is-long-enough-for-hmac-signing")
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


def server_payload(**overrides):
    return {
        "name": "Managed server",
        "protocol": "VLESS",
        "country_code": None,
        "country_name_fa": None,
        "country_name_en": None,
        "location_verified": False,
        "enabled": True,
        "config": "vless://example-profile",
        **overrides,
    }


# ---------------------------------------------------------------------------
# Runtime secret validation
# ---------------------------------------------------------------------------


@pytest.mark.parametrize(
    "overrides",
    [
        {"ADMIN_USERNAME": ""},
        {"ADMIN_USERNAME": "x" * 129},
        {"ADMIN_PASSWORD": "short"},
        {"ADMIN_PASSWORD": "x" * 513},
        {"JWT_SECRET": "short"},
        {"JWT_SECRET": "please-replace-with-a-real-secret-xxxxxxxxx"},
        {"TOKEN_TTL_MINUTES": 4},
        {"TOKEN_TTL_MINUTES": 241},
    ],
)
def test_check_runtime_secrets_rejects_misconfiguration(monkeypatch, overrides):
    monkeypatch.setattr(main, "ADMIN_USERNAME", "owner")
    monkeypatch.setattr(main, "ADMIN_PASSWORD", "correct-horse-battery-staple")
    monkeypatch.setattr(main, "JWT_SECRET", "a-test-secret-that-is-long-enough-for-hmac-signing")
    monkeypatch.setattr(main, "TOKEN_TTL_MINUTES", 30)
    for key, value in overrides.items():
        monkeypatch.setattr(main, key, value)
    with pytest.raises(RuntimeError):
        main.check_runtime_secrets()


def test_check_runtime_secrets_accepts_valid_configuration(monkeypatch):
    monkeypatch.setattr(main, "ADMIN_USERNAME", "owner")
    monkeypatch.setattr(main, "ADMIN_PASSWORD", "correct-horse-battery-staple")
    monkeypatch.setattr(main, "JWT_SECRET", "a-test-secret-that-is-long-enough-for-hmac-signing")
    monkeypatch.setattr(main, "TOKEN_TTL_MINUTES", 30)
    assert main.check_runtime_secrets() is None


# ---------------------------------------------------------------------------
# Login throttling internals
# ---------------------------------------------------------------------------


def test_login_is_limited_counts_only_recent_attempts(monkeypatch):
    main._login_attempts.clear()
    now = 1000.0
    monkeypatch.setattr(main.time, "monotonic", lambda: now)

    main._login_attempts["host"] = [now - 400, now - 301]  # outside the 5-minute window
    assert main.login_is_limited("host") is False
    # Expired attempts are pruned from the tracked state.
    assert main._login_attempts["host"] == []

    main._login_attempts["host"] = [now - 1] * 8
    assert main.login_is_limited("host") is True


def test_login_is_limited_defaults_to_false_for_unknown_keys(monkeypatch):
    main._login_attempts.clear()
    monkeypatch.setattr(main.time, "monotonic", lambda: 0.0)
    assert main.login_is_limited("never-seen") is False


# ---------------------------------------------------------------------------
# Database adapter
# ---------------------------------------------------------------------------


class RecordingConnection:
    def __init__(self):
        self.statements = []

    def execute(self, statement, parameters=()):
        self.statements.append((statement, parameters))


def test_database_connection_translates_placeholders_for_postgres():
    connection = RecordingConnection()
    wrapped = main.DatabaseConnection(connection, postgres=True)
    wrapped.execute("SELECT * FROM servers WHERE id = ?", ("abc",))
    assert connection.statements == [("SELECT * FROM servers WHERE id = %s", ("abc",))]


def test_database_connection_keeps_sqlite_placeholders():
    connection = RecordingConnection()
    wrapped = main.DatabaseConnection(connection, postgres=False)
    wrapped.execute("SELECT * FROM servers WHERE id = ?", ("abc",))
    assert connection.statements == [("SELECT * FROM servers WHERE id = ?", ("abc",))]


# ---------------------------------------------------------------------------
# Admin token authorization failures
# ---------------------------------------------------------------------------


def _forge_admin_token(*, scope: str, sub: str) -> str:
    now = datetime.now(timezone.utc)
    return jwt.encode(
        {
            "sub": sub,
            "scope": scope,
            "iss": main.TOKEN_ISSUER,
            "iat": now,
            "exp": now + timedelta(minutes=30),
        },
        "a-test-secret-that-is-long-enough-for-hmac-signing",
        algorithm="HS256",
    )


def test_admin_routes_reject_client_scoped_tokens(client):
    token = _forge_admin_token(scope="client", sub="owner")
    response = client.get(
        "/api/v1/admin/servers",
        headers={"Authorization": f"Bearer {token}"},
    )
    assert response.status_code == 403
    assert response.json()["detail"] == "Insufficient privileges"


def test_admin_routes_reject_tokens_for_another_subject(client):
    token = _forge_admin_token(scope="admin", sub="someone-else")
    response = client.get(
        "/api/v1/admin/servers",
        headers={"Authorization": f"Bearer {token}"},
    )
    assert response.status_code == 403
    assert response.json()["detail"] == "Insufficient privileges"


def test_expired_admin_token_is_rejected(client):
    now = datetime.now(timezone.utc)
    token = jwt.encode(
        {
            "sub": "owner",
            "scope": "admin",
            "iss": main.TOKEN_ISSUER,
            "iat": now - timedelta(hours=2),
            "exp": now - timedelta(hours=1),
        },
        "a-test-secret-that-is-long-enough-for-hmac-signing",
        algorithm="HS256",
    )
    response = client.get(
        "/api/v1/admin/servers",
        headers={"Authorization": f"Bearer {token}"},
    )
    assert response.status_code == 401
    assert response.json()["detail"] == "Invalid or expired token"


# ---------------------------------------------------------------------------
# Readiness
# ---------------------------------------------------------------------------


def test_ready_reports_503_when_the_database_is_unavailable(client, monkeypatch):
    @contextmanager
    def broken_database():
        raise RuntimeError("database offline")
        yield None

    monkeypatch.setattr(main, "database", broken_database)
    response = client.get("/ready")
    assert response.status_code == 503
    assert response.json()["detail"] == "Database unavailable"


# ---------------------------------------------------------------------------
# Server CRUD edge cases
# ---------------------------------------------------------------------------


def test_admin_server_crud_roundtrip_and_missing_records(client):
    headers = admin_headers(client)

    created = client.post(
        "/api/v1/admin/servers",
        headers=headers,
        json=server_payload(),
    )
    assert created.status_code == 201
    server_id = created.json()["id"]

    listed = client.get("/api/v1/admin/servers", headers=headers)
    assert listed.status_code == 200
    assert listed.json()["servers"][0]["id"] == server_id

    updated = client.put(
        f"/api/v1/admin/servers/{server_id}",
        headers=headers,
        json=server_payload(name="Rotated server", config="vless://rotated-profile", enabled=False),
    )
    assert updated.status_code == 200
    assert updated.json()["name"] == "Rotated server"
    assert updated.json()["enabled"] is False

    detail = client.get(
        f"/api/v1/admin/servers/{server_id}",
        headers=headers,
    )
    assert detail.status_code == 200
    assert detail.json()["config"] == "vless://rotated-profile"

    deleted = client.delete(
        f"/api/v1/admin/servers/{server_id}",
        headers=headers,
    )
    assert deleted.status_code == 204

    missing_detail = client.get(
        f"/api/v1/admin/servers/{server_id}",
        headers=headers,
    )
    assert missing_detail.status_code == 404
    assert missing_detail.json()["detail"] == "Server not found"

    missing_update = client.put(
        f"/api/v1/admin/servers/{server_id}",
        headers=headers,
        json=server_payload(),
    )
    assert missing_update.status_code == 404

    missing_delete = client.delete(
        f"/api/v1/admin/servers/{server_id}",
        headers=headers,
    )
    assert missing_delete.status_code == 404


# ---------------------------------------------------------------------------
# Announcement edge cases
# ---------------------------------------------------------------------------


def test_missing_announcements_return_404(client):
    headers = admin_headers(client)

    missing_update = client.put(
        "/api/v1/admin/home-content/announcements/no-such-item",
        headers=headers,
        json={"message": "Nothing to update", "enabled": True, "sort_order": 1},
    )
    assert missing_update.status_code == 404
    assert missing_update.json()["detail"] == "Announcement not found"

    missing_delete = client.delete(
        "/api/v1/admin/home-content/announcements/no-such-item",
        headers=headers,
    )
    assert missing_delete.status_code == 404
    assert missing_delete.json()["detail"] == "Announcement not found"


def test_announcement_sort_order_bounds_are_enforced(client):
    headers = admin_headers(client)
    for sort_order in (-1, 100001):
        response = client.post(
            "/api/v1/admin/home-content/announcements",
            headers=headers,
            json={"message": "Nova maintenance", "enabled": True, "sort_order": sort_order},
        )
        assert response.status_code == 422


# ---------------------------------------------------------------------------
# Admin dashboard
# ---------------------------------------------------------------------------


def test_admin_dashboard_is_served_without_caching(client):
    response = client.get("/admin")
    assert response.status_code == 200
    assert "text/html" in response.headers["content-type"]
    assert response.headers["cache-control"] == "no-store"
    assert b"<html" in response.content.lower()