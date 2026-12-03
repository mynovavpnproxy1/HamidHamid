def test_new_device_is_auto_approved_and_admin_can_revoke_it(client):
    headers = admin_headers(client)
    created = client.post(
        "/api/v1/admin/servers",
        headers=headers,
        json=server_payload(),
    )
    assert created.status_code == 201
    server_id = created.json()["id"]

    device_id = "a" * 64
    registration = client.post(
        "/api/v1/client/register",
        json={"device_id": device_id},
    )
    assert registration.status_code == 200
    assert registration.headers["cache-control"] == "no-store"

    devices = client.get("/api/v1/admin/devices", headers=headers)
    assert devices.status_code == 200
    assert any(
        item["device_id"] == device_id and item["enabled"]
        for item in devices.json()["devices"]
    )

    token = registration.json()["access_token"]
    profile = client.get(
        f"/api/v1/servers/{server_id}/config",
        headers={"Authorization": f"Bearer {token}"},
    )
    assert profile.status_code == 200
    assert profile.json()["config"] == "vless://example-profile"

    revoked = client.put(
        f"/api/v1/admin/devices/{device_id}",
        headers=headers,
        json={"enabled": False},
    )
    assert revoked.status_code == 200

    re_registration = client.post(
        "/api/v1/client/register",
        json={"device_id": device_id},
    )
    assert re_registration.status_code == 403
