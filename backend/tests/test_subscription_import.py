from __future__ import annotations

import base64
import json

import pytest
from fastapi.testclient import TestClient
from pydantic import ValidationError

from app import main


@pytest.fixture()
def client(tmp_path, monkeypatch):
    monkeypatch.setattr(main, "DB_PATH", str(tmp_path / "subscription-test.sqlite3"))
    monkeypatch.setattr(main, "DATABASE_URL", "")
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


def test_subscription_import_detects_multiple_protocols_and_skips_duplicates(client, monkeypatch):
    vmess = base64.urlsafe_b64encode(json.dumps({
        "v": "2", "ps": "Germany node", "add": "vpn.example.net", "port": "443",
        "id": "00000000-0000-0000-0000-000000000001", "net": "tcp"
    }).encode()).decode().rstrip("=")
    subscription = "\n".join([
        "vless://user@vless.example.net:443?security=tls#France",
        "vmess://" + vmess,
        "trojan://password@trojan.example.net:443#Netherlands",
        "ss://YWVzLTI1Ni1nY206cGFzcw==@ss.example.net:8388#Sweden",
        "not-a-profile",
    ])
    monkeypatch.setattr(main, "fetch_subscription_text", lambda url: subscription)
    headers = admin_headers(client)

    first = client.post(
        "/api/v1/admin/subscriptions/import",
        headers=headers,
        json={"url": "https://subscriptions.example.net/user/token", "enabled": True},
    )
    assert first.status_code == 200
    assert first.json()["imported_count"] == 4
    assert first.json()["duplicate_count"] == 0
    assert first.json()["invalid_line_count"] == 1
    assert {item["protocol"] for item in first.json()["servers"]} == {
        "VLESS", "VMESS", "TROJAN", "SHADOWSOCKS"
    }

    second = client.post(
        "/api/v1/admin/subscriptions/import",
        headers=headers,
        json={"url": "https://subscriptions.example.net/user/token", "enabled": True},
    )
    assert second.status_code == 200
    assert second.json()["imported_count"] == 0
    assert second.json()["duplicate_count"] == 4
    assert len(client.get("/api/v1/servers").json()["servers"]) == 4
    assert all("config" not in item for item in client.get("/api/v1/servers").json()["servers"])


def test_subscription_import_accepts_base64_wrapped_content(client, monkeypatch):
    payload = "vless://user@node.example.net:443#Node 1\nss://YWVzLTI1Ni1nY206cGFzcw==@ss.example.net:8388#Node 2"
    encoded = base64.urlsafe_b64encode(payload.encode()).decode().rstrip("=")
    monkeypatch.setattr(main, "fetch_subscription_text", lambda url: encoded)
    response = client.post(
        "/api/v1/admin/subscriptions/import",
        headers=admin_headers(client),
        json={"url": "https://subscriptions.example.net/sub", "enabled": False},
    )
    assert response.status_code == 200
    assert response.json()["imported_count"] == 2
    assert response.json()["enabled"] is False
    assert client.get("/api/v1/servers").json()["servers"] == []


def test_subscription_import_requires_admin_authentication(client):
    response = client.post(
        "/api/v1/admin/subscriptions/import",
        json={"url": "https://subscriptions.example.net/sub"},
    )
    assert response.status_code == 401


def test_subscription_url_must_be_https_without_embedded_credentials():
    with pytest.raises(ValidationError):
        main.SubscriptionImportInput(url="http://subscriptions.example.net/sub")
    with pytest.raises(ValidationError):
        main.SubscriptionImportInput(url="https://user:pass@subscriptions.example.net/sub")


def test_subscription_parser_ignores_unsupported_lines():
    profiles, invalid = main.subscription_profiles(
        "vless://user@node.example.net:443\nwg://unsupported\n# comment\n"
    )
    assert len(profiles) == 1
    assert profiles[0][0] == "VLESS"
    assert invalid == 1
