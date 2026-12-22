from __future__ import annotations

import httpx
import pytest
from fastapi.testclient import TestClient

from app import main
from app import vox_client


@pytest.fixture()
def client(tmp_path, monkeypatch):
    monkeypatch.setattr(main, "DB_PATH", str(tmp_path / "vox-test.sqlite3"))
    monkeypatch.setattr(main, "ADMIN_USERNAME", "owner")
    monkeypatch.setattr(main, "ADMIN_PASSWORD", "correct-horse-battery-staple")
    monkeypatch.setattr(main, "JWT_SECRET", "a-test-secret-that-is-long-enough-for-hmac-signing")
    monkeypatch.setattr(main, "TOKEN_TTL_MINUTES", 30)
    monkeypatch.setenv("VOX_API_KEY", "vxk_test_secret")
    main._login_attempts.clear()
    with TestClient(main.app) as test_client:
        yield test_client


def _registered_client_token(client: TestClient, device_id: str) -> str:
    registered = client.post("/api/v1/client/register", json={"device_id": device_id})
    assert registered.status_code == 200
    return registered.json()["access_token"]

def test_vox_locations_and_fresh_vless_config_are_server_side_and_authenticated(client, monkeypatch):
    device_id = "c" * 64
    token = _registered_client_token(client, device_id)
    calls = []

    def fake_request(method, url, *, headers, params=None, json=None, timeout=None):
        calls.append((method, url, headers, params, json, timeout))
        request = httpx.Request(method, url)
        if method == "GET" and url.endswith("/locations"):
            return httpx.Response(200, json={"locations": [{"id": "de-frankfurt", "protocols": ["vless"]}]}, request=request)
        if method == "POST" and url.endswith("/users"):
            return httpx.Response(200, json={"user": {"external_id": json["external_id"], "status": "active"}, "created": True}, request=request)
        if method == "GET" and url.endswith(f"/users/nova_{device_id}/config"):
            return httpx.Response(200, json={
                "external_id": f"nova_{device_id}",
                "location": "de-frankfurt",
                "location_label": "Germany (Frankfurt)",
                "protocol": "vless",
                "config": "vless://private-config",
                "xray_outbound": {"protocol": "vless"},
            }, request=request)
        return httpx.Response(404, json={"detail": "not_found"}, request=request)

    monkeypatch.setattr(vox_client.httpx, "request", fake_request)
    headers = {"Authorization": f"Bearer {token}"}

    locations = client.get("/api/v1/vox/locations?protocol=vless", headers=headers)
    assert locations.status_code == 200
    assert locations.json()["locations"][0]["id"] == "de-frankfurt"

    config = client.get(
        "/api/v1/vox/config?location=de-frankfurt&protocol=vless",
        headers=headers,
    )
    assert config.status_code == 200
    assert config.headers["cache-control"] == "no-store"
    assert config.json()["config"] == "vless://private-config"
    assert config.json()["external_id"] == f"nova_{device_id}"
    assert len(calls) == 3
    assert all(call[2]["Authorization"] == "Bearer vxk_test_secret" for call in calls)
    assert all("vxk_test_secret" not in str(call[3:5]) for call in calls)


def test_admin_can_disable_and_reenable_vox_routes(client):
    admin = client.post(
        "/api/v1/admin/login",
        json={"username": "owner", "password": "correct-horse-battery-staple"},
    )
    assert admin.status_code == 200
    headers = {"Authorization": f"Bearer {admin.json()['access_token']}"}

    settings = client.get("/api/v1/admin/integrations/vox", headers=headers)
    assert settings.status_code == 200
    assert settings.json()["enabled"] is True

    disabled = client.put(
        "/api/v1/admin/integrations/vox",
        headers=headers,
        json={"enabled": False},
    )
    assert disabled.status_code == 200
    assert disabled.json()["enabled"] is False
    assert client.get("/api/v1/vox/locations?protocol=vless").status_code == 503

    enabled = client.put(
        "/api/v1/admin/integrations/vox",
        headers=headers,
        json={"enabled": True},
    )
    assert enabled.status_code == 200
    assert enabled.json()["enabled"] is True


def test_vox_routes_require_registered_client_and_secret(client, monkeypatch):
    assert client.get("/api/v1/vox/config?location=de-frankfurt").status_code == 401
    token = _registered_client_token(client, "d" * 64)
    monkeypatch.delenv("VOX_API_KEY", raising=False)
    # Public location metadata may legitimately be served from the one-hour
    # cache after the upstream key is removed. Verify a cache miss with a
    # fresh client so this test is independent of other tests' cache state.
    with pytest.raises(vox_client.HTTPException) as error:
        vox_client.VoxClient().locations()
    assert error.value.status_code == 503
    assert error.value.detail == "Vox integration is not configured"



def test_vox_wireguard_routes_return_wireguard_config(client, monkeypatch):
    device_id = "f" * 64
    token = _registered_client_token(client, device_id)

    def fake_request(method, url, *, headers, params=None, json=None, timeout=None):
        request = httpx.Request(method, url)
        if method == "GET" and url.endswith("/locations"):
            return httpx.Response(200, json={"locations": [{"id": "de-frankfurt", "protocols": ["wireguard"]}]}, request=request)
        if method == "POST" and url.endswith("/users"):
            return httpx.Response(200, json={"user": {"external_id": json["external_id"], "status": "active"}}, request=request)
        if method == "GET" and url.endswith(f"/users/nova_{device_id}/config"):
            return httpx.Response(200, json={
                "protocol": "wireguard",
                "config": "[Interface]\nPrivateKey = private\nAddress = 10.0.0.2/32\n[Peer]\nPublicKey = public\nEndpoint = example.com:51820\nAllowedIPs = 0.0.0.0/0",
            }, request=request)
        return httpx.Response(404, json={"detail": "not_found"}, request=request)

    monkeypatch.setattr(vox_client.httpx, "request", fake_request)
    headers = {"Authorization": f"Bearer {token}"}
    locations = client.get("/api/v1/vox/locations?protocol=wireguard")
    assert locations.status_code == 200
    assert locations.json()["locations"][0]["protocols"] == ["wireguard"]
    config = client.get(
        "/api/v1/vox/config?location=de-frankfurt&protocol=wireguard",
        headers=headers,
    )
    assert config.status_code == 200
    assert config.json()["protocol"] == "wireguard"
    assert config.json()["config"].startswith("[Interface]")


def test_vox_upstream_failure_logs_status_without_secrets_or_body(monkeypatch, caplog):
    client = vox_client.VoxClient(api_key="vxk_private_test_key")

    def rejected_request(method, url, *, headers, params=None, json=None, timeout=None):
        request = httpx.Request(method, url)
        return httpx.Response(
            401,
            json={"detail": "private upstream response body"},
            request=request,
        )

    monkeypatch.setattr(vox_client.httpx, "request", rejected_request)
    with pytest.raises(vox_client.HTTPException) as error:
        client.locations()
    assert error.value.status_code == 502
    assert "HTTP 401" in caplog.text
    assert "vxk_private_test_key" not in caplog.text
    assert "private upstream response body" not in caplog.text


def test_vox_protocol_route_rejects_unsupported_amneziawg(client):
    token = _registered_client_token(client, "e" * 64)
    response = client.get(
        "/api/v1/vox/locations?protocol=amneziawg",
        headers={"Authorization": f"Bearer {token}"},
    )
    assert response.status_code == 422
