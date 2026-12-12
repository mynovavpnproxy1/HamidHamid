from pydantic import ValidationError
import pytest
from app.main import ServerInput, AnnouncementInput


def test_valid_protocol_uri_matches_protocol():
    value = ServerInput(name="Node", protocol="VLESS", config="vless://profile")
    assert value.protocol == "VLESS"


def test_protocol_uri_mismatch_is_rejected():
    with pytest.raises(ValidationError):
        ServerInput(name="Node", protocol="VLESS", config="vmess://profile")


def test_json_profile_must_be_valid_object():
    with pytest.raises(ValidationError):
        ServerInput(name="Node", protocol="VLESS", config="{broken")


def test_verified_location_needs_code_and_name():
    with pytest.raises(ValidationError):
        ServerInput(name="Node", protocol="VLESS", location_verified=True, config="vless://profile")


def test_blank_and_whitespace_names_are_rejected():
    for name in ("", "   ", "\n"):
        with pytest.raises(ValidationError):
            ServerInput(name=name, protocol="VLESS", config="vless://profile")


def test_name_whitespace_is_trimmed():
    value = ServerInput(name="  Node  ", protocol="VLESS", config="vless://profile")
    assert value.name == "Node"


def test_protocol_is_normalized_to_uppercase():
    value = ServerInput(name="Node", protocol=" vless ", config="vless://profile")
    assert value.protocol == "VLESS"


def test_country_code_is_normalized_and_validated():
    value = ServerInput(name="Node", protocol="VLESS", country_code=" de ", config="vless://profile")
    assert value.country_code == "DE"

    for code in ("DEU", "12", "d", "D E"):
        with pytest.raises(ValidationError):
            ServerInput(name="Node", protocol="VLESS", country_code=code, config="vless://profile")

    # Empty and blank country codes mean "no country" and normalize to None.
    for code in ("", "  "):
        value = ServerInput(name="Node", protocol="VLESS", country_code=code, config="vless://profile")
        assert value.country_code is None


def test_blank_config_is_rejected():
    for config in ("", "   "):
        with pytest.raises(ValidationError):
            ServerInput(name="Node", protocol="VLESS", config=config)


def test_wireguard_profile_requires_private_key_and_address():
    profile = "[Interface]\nAddress = 10.66.0.2/32\n\n[Peer]\nPublicKey = key\nEndpoint = vpn.example.com:51820\nAllowedIPs = 0.0.0.0/0"
    with pytest.raises(ValidationError, match=r"PrivateKey and Address"):
        ServerInput(name="Node", protocol="WIREGUARD", config=profile)


def test_wireguard_peer_requires_public_key_endpoint_and_allowed_ips():
    profile = "[Interface]\nPrivateKey = key\nAddress = 10.66.0.2/32\n\n[Peer]\nAllowedIPs = 0.0.0.0/0"
    with pytest.raises(ValidationError, match=r"PublicKey, Endpoint and AllowedIPs"):
        ServerInput(name="Node", protocol="WIREGUARD", config=profile)


def test_wireguard_protocol_requires_an_ini_profile():
    with pytest.raises(ValidationError, match="WireGuard protocol requires"):
        ServerInput(name="Node", protocol="WIREGUARD", config="vless://profile")


def test_ini_profile_cannot_be_saved_under_an_xray_protocol():
    profile = "[Interface]\nPrivateKey = key\nAddress = 10.66.0.2/32\n\n[Peer]\nPublicKey = key\nEndpoint = vpn.example.com:51820\nAllowedIPs = 0.0.0.0/0"
    with pytest.raises(ValidationError, match="WireGuard INI profile requires"):
        ServerInput(name="Node", protocol="VLESS", config=profile)


def test_complete_wireguard_profile_is_accepted():
    profile = """[Interface]
PrivateKey = AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=
Address = 10.66.0.2/32
DNS = 1.1.1.1

[Peer]
PublicKey = BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB=
Endpoint = vpn.example.com:51820
AllowedIPs = 0.0.0.0/0, ::/0
PersistentKeepalive = 25
"""
    value = ServerInput(name="Node", protocol="WIREGUARD", config=profile)
    assert value.protocol == "WIREGUARD"


def test_json_object_profile_is_accepted_for_xray_protocols():
    value = ServerInput(name="Node", protocol="VLESS", config='{"outbounds": [{"protocol": "vless"}]}')
    assert value.config.startswith("{")


def test_unstructured_profile_text_is_rejected():
    with pytest.raises(ValidationError, match="supported protocol URI"):
        ServerInput(name="Node", protocol="VLESS", config="just some text")


def test_announcement_blank_message_is_rejected():
    for message in ("", "   "):
        with pytest.raises(ValidationError):
            AnnouncementInput(message=message)


def test_announcement_sort_order_bounds():
    assert AnnouncementInput(message="ok", sort_order=0).sort_order == 0
    assert AnnouncementInput(message="ok", sort_order=100000).sort_order == 100000
    for sort_order in (-1, 100001):
        with pytest.raises(ValidationError):
            AnnouncementInput(message="ok", sort_order=sort_order)
