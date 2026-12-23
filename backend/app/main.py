from __future__ import annotations

from .Profile_delivery import install_profile_delivery
from .vox_client import install_vox_routes

import base64
import hmac
import ipaddress
import json
import os
import re
import secrets
import sqlite3
import socket
import time
from contextlib import contextmanager
from datetime import datetime, timedelta, timezone
from pathlib import Path
from typing import Any, Iterator, Mapping
from urllib.parse import unquote, urlsplit

import httpx

from fastapi import Depends, FastAPI, Header, HTTPException, Request, Response, status
from fastapi.responses import FileResponse
from jose import JWTError, jwt
from pydantic import BaseModel, Field, field_validator, model_validator

APP_DIR = Path(__file__).resolve().parent
DB_PATH = os.getenv("DATABASE_PATH", str(APP_DIR.parent / "nova.sqlite3"))
DATABASE_URL = os.getenv("DATABASE_URL", "").strip()
ADMIN_USERNAME = os.getenv("ADMIN_USERNAME", "")
ADMIN_PASSWORD = os.getenv("ADMIN_PASSWORD", "")
JWT_SECRET = os.getenv("JWT_SECRET", "")
TOKEN_TTL_MINUTES = int(os.getenv("TOKEN_TTL_MINUTES", "30"))
ALGORITHM = "HS256"
TOKEN_ISSUER = "nova-vpn-api"
SUPPORTED_PROTOCOLS = {"VLESS", "VMESS", "TROJAN", "SHADOWSOCKS", "WIREGUARD"}
COUNTRY_CODE = re.compile(r"^[A-Z]{2}$")
PROFILE_SCHEMES = {
    "VLESS": {"vless"},
    "VMESS": {"vmess"},
    "TROJAN": {"trojan"},
    "SHADOWSOCKS": {"ss", "shadowsocks"},
}

app = FastAPI(title="NOVA VPN API", version="0.3.0", docs_url=None, redoc_url=None)
_login_attempts: dict[str, list[float]] = {}


def utc_now() -> str:
    return datetime.now(timezone.utc).isoformat()


def check_runtime_secrets() -> None:
    if not ADMIN_USERNAME.strip() or len(ADMIN_USERNAME) > 128:
        raise RuntimeError("Set ADMIN_USERNAME to a non-empty value of at most 128 characters")
    if len(ADMIN_PASSWORD) < 16 or len(ADMIN_PASSWORD) > 512:
        raise RuntimeError("Set a unique ADMIN_PASSWORD between 16 and 512 characters")
    if len(JWT_SECRET) < 32 or "replace-with" in JWT_SECRET:
        raise RuntimeError("Set JWT_SECRET to at least 32 random characters")
    if not 5 <= TOKEN_TTL_MINUTES <= 240:
        raise RuntimeError("TOKEN_TTL_MINUTES must be between 5 and 240")


class DatabaseConnection:
    """Small SQL compatibility layer for SQLite and managed PostgreSQL."""

    def __init__(self, connection, *, postgres: bool):
        self._connection = connection
        self._postgres = postgres

    def execute(self, statement: str, parameters=()):
        if self._postgres:
            statement = statement.replace("?", "%s")
        return self._connection.execute(statement, parameters)


@contextmanager
def database() -> Iterator[DatabaseConnection]:
    if DATABASE_URL:
        if not DATABASE_URL.startswith(("postgres://", "postgresql://")):
            raise RuntimeError("DATABASE_URL must be a PostgreSQL connection string")
        import psycopg
        from psycopg.rows import dict_row

        conn = psycopg.connect(
            DATABASE_URL,
            row_factory=dict_row,
            connect_timeout=10,
        )
        wrapped = DatabaseConnection(conn, postgres=True)
    else:
        path = Path(DB_PATH)
        path.parent.mkdir(parents=True, exist_ok=True)
        conn = sqlite3.connect(path, timeout=10)
        conn.row_factory = sqlite3.Row
        conn.execute("PRAGMA foreign_keys = ON")
        wrapped = DatabaseConnection(conn, postgres=False)

    try:
        yield wrapped
        conn.commit()
    except Exception:
        conn.rollback()
        raise
    finally:
        conn.close()


def initialize_database() -> None:
    with database() as conn:
        conn.execute("""
            CREATE TABLE IF NOT EXISTS servers (
                id TEXT PRIMARY KEY,
                name TEXT NOT NULL,
                protocol TEXT NOT NULL,
                country_code TEXT,
                country_name_fa TEXT,
                country_name_en TEXT,
                location_name_fa TEXT,
                location_name_en TEXT,
                location_verified INTEGER NOT NULL DEFAULT 0,
                enabled INTEGER NOT NULL DEFAULT 0,
                config TEXT NOT NULL,
                updated_at TEXT NOT NULL
            )
        """)
        # Safe additive migration for databases created by earlier app versions.
        if conn._postgres:
            existing = {row["column_name"] for row in conn.execute(
                "SELECT column_name FROM information_schema.columns "
                "WHERE table_schema = current_schema() AND table_name = 'servers'"
            ).fetchall()}
        else:
            existing = {row["name"] for row in conn.execute("PRAGMA table_info(servers)").fetchall()}
        for column in ("location_name_fa", "location_name_en"):
            if column not in existing:
                conn.execute(f"ALTER TABLE servers ADD COLUMN {column} TEXT")

        conn.execute("""CREATE TABLE IF NOT EXISTS announcements (
            id TEXT PRIMARY KEY,
            message TEXT NOT NULL,
            enabled INTEGER NOT NULL DEFAULT 0,
            sort_order INTEGER NOT NULL DEFAULT 0,
            updated_at TEXT NOT NULL
        )""")


@app.on_event("startup")
def startup() -> None:
    check_runtime_secrets()
    initialize_database()


@app.middleware("http")
async def add_security_headers(request: Request, call_next):
    response = await call_next(request)
    response.headers.setdefault("X-Content-Type-Options", "nosniff")
    response.headers.setdefault("X-Frame-Options", "DENY")
    response.headers.setdefault("Referrer-Policy", "no-referrer")
    response.headers.setdefault("Permissions-Policy", "camera=(), microphone=(), geolocation=()")
    if request.url.path == "/admin" or request.url.path.startswith("/api/v1/admin/") or request.url.path.endswith("/config"):
        response.headers["Cache-Control"] = "no-store"
    return response


class LoginPayload(BaseModel):
    username: str = Field(min_length=1, max_length=128)
    password: str = Field(min_length=1, max_length=512)


class ServerInput(BaseModel):
    name: str = Field(min_length=1, max_length=80)
    protocol: str = Field(min_length=2, max_length=24)
    country_code: str | None = None
    country_name_fa: str | None = Field(default=None, max_length=80)
    country_name_en: str | None = Field(default=None, max_length=80)
    location_name_fa: str | None = Field(default=None, max_length=80)
    location_name_en: str | None = Field(default=None, max_length=80)
    location_verified: bool = False
    enabled: bool = False
    config: str = Field(min_length=1, max_length=200_000)

    @field_validator("name")
    @classmethod
    def name_not_blank(cls, value: str) -> str:
        value = value.strip()
        if not value:
            raise ValueError("Name cannot be blank")
        return value

    @field_validator("protocol")
    @classmethod
    def protocol_supported(cls, value: str) -> str:
        normalized = value.strip().upper()
        if normalized not in SUPPORTED_PROTOCOLS:
            raise ValueError("Unsupported protocol")
        return normalized

    @field_validator("country_code")
    @classmethod
    def country_code_format(cls, value: str | None) -> str | None:
        if value is None or value.strip() == "":
            return None
        value = value.strip().upper()
        if not COUNTRY_CODE.fullmatch(value):
            raise ValueError("Country code must be a two-letter ISO code")
        return value

    @field_validator("config")
    @classmethod
    def config_has_supported_syntax(cls, value: str) -> str:
        value = value.strip()
        if not value:
            raise ValueError("Configuration cannot be blank")
        if re.search(r"^\[Interface\]\s*$", value, re.MULTILINE | re.IGNORECASE):
            sections: dict[str, set[str]] = {}
            current = ""
            for raw_line in value.splitlines():
                line = raw_line.split("#", 1)[0].split(";", 1)[0].strip()
                if not line:
                    continue
                section = re.fullmatch(r"\[([^]]+)\]", line)
                if section:
                    current = section.group(1).strip().lower()
                    sections.setdefault(current, set())
                    continue
                if "=" in line and current:
                    sections[current].add(line.split("=", 1)[0].strip().lower())
            if not {"privatekey", "address"}.issubset(sections.get("interface", set())):
                raise ValueError("WireGuard [Interface] requires PrivateKey and Address")
            if not {"publickey", "endpoint", "allowedips"}.issubset(sections.get("peer", set())):
                raise ValueError("WireGuard [Peer] requires PublicKey, Endpoint and AllowedIPs")
        elif "://" in value:
            scheme = value.split("://", 1)[0].lower()
            known_schemes = {item for schemes in PROFILE_SCHEMES.values() for item in schemes}
            if scheme not in known_schemes:
                raise ValueError("Unsupported profile URI scheme")
        elif value.startswith("{"):
            try:
                parsed = json.loads(value)
            except json.JSONDecodeError as exc:
                raise ValueError("Profile JSON is malformed") from exc
            if not isinstance(parsed, dict):
                raise ValueError("Profile JSON must be an object")
        else:
            raise ValueError("Profile must be a supported protocol URI, WireGuard INI or JSON object")
        return value

    @model_validator(mode="after")
    def validate_profile_protocol_and_location(self):
        is_wireguard = bool(re.search(r"^\[Interface\]\s*$", self.config, re.MULTILINE | re.IGNORECASE))
        if self.protocol == "WIREGUARD" and not is_wireguard:
            raise ValueError("WireGuard protocol requires a wg-quick INI profile")
        if is_wireguard and self.protocol != "WIREGUARD":
            raise ValueError("WireGuard INI profile requires the WireGuard protocol")
        if "://" in self.config:
            scheme = self.config.split("://", 1)[0].lower()
            if scheme not in PROFILE_SCHEMES[self.protocol]:
                raise ValueError("Profile URI scheme does not match the selected protocol")
        if self.location_verified and (not self.country_code or not (self.country_name_fa or self.country_name_en)):
            raise ValueError("Verified location requires a country code and at least one country name")
        return self


class AnnouncementInput(BaseModel):
    message: str = Field(min_length=1, max_length=500)
    enabled: bool = False
    sort_order: int = Field(default=0, ge=0, le=100000)

    @field_validator("message")
    @classmethod
    def message_not_blank(cls, value: str) -> str:
        value = value.strip()
        if not value:
            raise ValueError("Message cannot be blank")
        return value



class SubscriptionImportInput(BaseModel):
    url: str = Field(min_length=12, max_length=2048)
    enabled: bool = True

    @field_validator("url")
    @classmethod
    def subscription_url_must_be_https(cls, value: str) -> str:
        value = value.strip()
        parsed = urlsplit(value)
        if parsed.scheme != "https" or not parsed.hostname or parsed.username or parsed.password:
            raise ValueError("Subscription URL must be a valid HTTPS URL without embedded credentials")
        return value


def fetch_subscription_text(url: str) -> str:
    """Fetch a bounded text subscription from a public HTTPS host; never follow redirects."""
    parsed = urlsplit(url)
    host = parsed.hostname or ""
    try:
        resolved = socket.getaddrinfo(host, parsed.port or 443, type=socket.SOCK_STREAM)
    except socket.gaierror as exc:
        raise HTTPException(status_code=502, detail="Subscription host could not be resolved") from exc
    addresses = {item[4][0] for item in resolved}
    if not addresses or any(not ipaddress.ip_address(address).is_global for address in addresses):
        raise HTTPException(status_code=400, detail="Subscription host must resolve only to public IP addresses")
    try:
        with httpx.Client(timeout=12.0, follow_redirects=False, trust_env=False) as client:
            with client.stream("GET", url, headers={"Accept": "text/plain, */*"}) as response:
                if 300 <= response.status_code < 400:
                    raise HTTPException(status_code=400, detail="Subscription redirects are not accepted; use its final HTTPS URL")
                response.raise_for_status()
                chunks: list[bytes] = []
                size = 0
                for chunk in response.iter_bytes():
                    size += len(chunk)
                    if size > 1_000_000:
                        raise HTTPException(status_code=413, detail="Subscription is larger than the 1 MB import limit")
                    chunks.append(chunk)
        return b"".join(chunks).decode("utf-8-sig").strip()
    except HTTPException:
        raise
    except (httpx.HTTPError, UnicodeDecodeError) as exc:
        raise HTTPException(status_code=502, detail="Could not read the subscription as UTF-8 text") from exc


def decode_subscription_text(raw: str) -> str:
    text = raw.strip()
    known_prefixes = ("vless://", "vmess://", "trojan://", "ss://", "shadowsocks://")
    if any(line.strip().lower().startswith(known_prefixes) for line in text.splitlines()):
        return text
    compact = re.sub(r"\\s+", "", text)
    if not compact or len(compact) > 1_400_000:
        return text
    try:
        decoded = base64.urlsafe_b64decode(compact + "=" * (-len(compact) % 4)).decode("utf-8-sig").strip()
    except (ValueError, UnicodeDecodeError):
        return text
    if any(line.strip().lower().startswith(known_prefixes) for line in decoded.splitlines()):
        return decoded
    return text


def subscription_profiles(raw: str) -> tuple[list[tuple[str, str]], int]:
    text = decode_subscription_text(raw)
    schemes = {
        "vless": "VLESS",
        "vmess": "VMESS",
        "trojan": "TROJAN",
        "ss": "SHADOWSOCKS",
        "shadowsocks": "SHADOWSOCKS",
    }
    profiles: list[tuple[str, str]] = []
    invalid = 0
    for line in text.splitlines():
        config = line.strip().lstrip("\\ufeff")
        if not config or config.startswith(("#", ";")):
            continue
        Consider implementing these tests if applicable:
1. Verify the enabled toggle and unverified location metadata.
2. Reject redirects, private host resolution, oversized responses, and more than 500 profiles.
3. Handle malformed Base64 input without returning an unexpected server error.
4. Decode Base64 subscriptions containing whitespace or line wrapping.
    return profiles, invalid



def admin_claims(authorization: str | None = Header(default=None)) -> dict:
    if not authorization or not authorization.startswith("Bearer "):
        raise HTTPException(status_code=401, detail="Admin authentication required")
    token = authorization[7:].strip()
    try:
        claims = jwt.decode(
            token,
            JWT_SECRET,
            algorithms=[ALGORITHM],
            issuer=TOKEN_ISSUER,
            options={"require_iss": True, "require_sub": True, "require_exp": True, "require_iat": True},
        )
    except JWTError as exc:
        raise HTTPException(status_code=401, detail="Invalid or expired token") from exc
    if claims.get("sub") != ADMIN_USERNAME or claims.get("scope") != "admin":
        raise HTTPException(status_code=403, detail="Insufficient privileges")
    return claims


def public_server(row: Mapping[str, Any]) -> dict:
    location_valid = bool(row["location_verified"])
    return {
        "id": row["id"],
        "name": row["name"],
        "protocol": row["protocol"],
        "country_code": row["country_code"] if location_valid else None,
        "country_name_fa": row["country_name_fa"] if location_valid else None,
        "country_name_en": row["country_name_en"] if location_valid else None,
        "location_name_fa": row["location_name_fa"] if location_valid else None,
        "location_name_en": row["location_name_en"] if location_valid else None,
        "location_verified": location_valid,
    }


def admin_server(row: Mapping[str, Any]) -> dict:
    result = public_server(row)
    result.update({"enabled": bool(row["enabled"]), "updated_at": row["updated_at"]})
    return result


def login_is_limited(key: str) -> bool:
    now = time.monotonic()
    attempts = [t for t in _login_attempts.get(key, []) if now - t < 300]
    _login_attempts[key] = attempts
    return len(attempts) >= 8


@app.get("/health")
def health() -> dict:
    # Liveness only; it deliberately does not claim that a VPN server is reachable.
    return {"status": "ok"}


@app.get("/ready")
def readiness() -> dict:
    # Readiness includes a live database round-trip for hosted deployments.
    try:
        with database() as conn:
            conn.execute("SELECT 1").fetchone()
    except Exception as exc:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="Database unavailable",
        ) from exc
    return {"status": "ready"}


@app.post("/api/v1/admin/login")
def login(payload: LoginPayload, request: Request) -> dict:
    # Do not trust X-Forwarded-For here. Configure trusted-proxy rate limiting at the edge.
    key = request.client.host if request.client else "unknown"
    if login_is_limited(key):
        raise HTTPException(status_code=429, detail="Too many login attempts")
    valid = hmac.compare_digest(payload.username, ADMIN_USERNAME) and hmac.compare_digest(
        payload.password, ADMIN_PASSWORD
    )
    if not valid:
        _login_attempts.setdefault(key, []).append(time.monotonic())
        raise HTTPException(status_code=401, detail="Invalid credentials")
    _login_attempts.pop(key, None)
    now = datetime.now(timezone.utc)
    expiry = now + timedelta(minutes=TOKEN_TTL_MINUTES)
    token = jwt.encode(
        {"sub": ADMIN_USERNAME, "scope": "admin", "iat": now, "exp": expiry, "iss": TOKEN_ISSUER, "jti": secrets.token_urlsafe(16)},
        JWT_SECRET,
        algorithm=ALGORITHM,
    )
    return {"access_token": token, "token_type": "bearer", "expires_in": TOKEN_TTL_MINUTES * 60}


@app.get("/api/v1/servers")
def list_servers() -> dict:
    with database() as conn:
        rows = conn.execute("SELECT * FROM servers WHERE enabled = 1 ORDER BY name").fetchall()
    return {"servers": [public_server(row) for row in rows]}



@app.get("/api/v1/admin/servers")
def admin_list_servers(_: dict = Depends(admin_claims)) -> dict:
    with database() as conn:
        rows = conn.execute("SELECT * FROM servers ORDER BY updated_at DESC").fetchall()
    return {"servers": [admin_server(row) for row in rows]}


@app.post("/api/v1/admin/servers", status_code=status.HTTP_201_CREATED)
def create_server(payload: ServerInput, _: dict = Depends(admin_claims)) -> dict:
    server_id = secrets.token_urlsafe(12)
    with database() as conn:
        conn.execute("""INSERT INTO servers
            (id, name, protocol, country_code, country_name_fa, country_name_en,
             location_name_fa, location_name_en, location_verified, enabled, config, updated_at)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)""",
            (server_id, payload.name, payload.protocol, payload.country_code,
             payload.country_name_fa, payload.country_name_en, payload.location_name_fa,
             payload.location_name_en, int(payload.location_verified), int(payload.enabled),
             payload.config, utc_now()))
        row = conn.execute("SELECT * FROM servers WHERE id = ?", (server_id,)).fetchone()
    return admin_server(row)


@app.post("/api/v1/admin/subscriptions/import")
def import_subscription(payload: SubscriptionImportInput, _: dict = Depends(admin_claims)) -> dict:
    raw = fetch_subscription_text(payload.url)
    profiles, invalid_lines = subscription_profiles(raw)
    if not profiles:
        raise HTTPException(status_code=422, detail="No supported VLESS, VMess, Trojan or Shadowsocks profiles were found")
    if len(profiles) > 500:
        raise HTTPException(status_code=413, detail="Subscription contains more than 500 profiles")

    imported: list[dict[str, str]] = []
    duplicates = 0
    with database() as conn:
        existing_rows = conn.execute("SELECT config FROM servers").fetchall()
        known = {row["config"] for row in existing_rows}
        for protocol, config in profiles:
            if config in known:
                duplicates += 1
                continue
            fragment = urlsplit(config).fragment
            display_name = unquote(fragment).strip() if fragment else ""
            if not display_name and protocol == "VMESS":
                try:
                    encoded = config.split("://", 1)[1]
                    decoded = base64.urlsafe_b64decode(encoded + "=" * (-len(encoded) % 4))
                    metadata = json.loads(decoded.decode("utf-8"))
                    display_name = str(metadata.get("ps") or "").strip()
                except (ValueError, UnicodeDecodeError, json.JSONDecodeError, AttributeError):
                    display_name = ""
            if not display_name:
                display_name = protocol.title()
            display_name = re.sub(r"[\\x00-\\x1f\\x7f]", "", display_name).strip()[:80] or protocol.title()
            server_id = secrets.token_urlsafe(12)
            conn.execute(
                """INSERT INTO servers
                (id, name, protocol, country_code, country_name_fa, country_name_en,
                 location_name_fa, location_name_en, location_verified, enabled, config, updated_at)
                VALUES (?, ?, ?, NULL, NULL, NULL, NULL, NULL, 0, ?, ?, ?)""",
                (server_id, display_name, protocol, int(payload.enabled), config, utc_now()),
            )
            known.add(config)
            imported.append({"id": server_id, "name": display_name, "protocol": protocol})
    return {
        "imported_count": len(imported),
        "duplicate_count": duplicates,
        "invalid_line_count": invalid_lines,
        "enabled": payload.enabled,
        "servers": imported,
    }


@app.get("/api/v1/admin/servers/{server_id}")
def admin_get_server(server_id: str, _: dict = Depends(admin_claims)) -> dict:
    with database() as conn:
        row = conn.execute("SELECT * FROM servers WHERE id = ?", (server_id,)).fetchone()
    if row is None:
        raise HTTPException(status_code=404, detail="Server not found")
    result = admin_server(row)
    result["config"] = row["config"]
    return result


@app.put("/api/v1/admin/servers/{server_id}")
def update_server(server_id: str, payload: ServerInput, _: dict = Depends(admin_claims)) -> dict:
    with database() as conn:
        cursor = conn.execute("""UPDATE servers SET name = ?, protocol = ?, country_code = ?,
            country_name_fa = ?, country_name_en = ?, location_name_fa = ?, location_name_en = ?,
            location_verified = ?, enabled = ?, config = ?, updated_at = ? WHERE id = ?""",
            (payload.name, payload.protocol, payload.country_code, payload.country_name_fa,
             payload.country_name_en, payload.location_name_fa, payload.location_name_en,
             int(payload.location_verified), int(payload.enabled), payload.config, utc_now(), server_id))
        if cursor.rowcount == 0:
            raise HTTPException(status_code=404, detail="Server not found")
        row = conn.execute("SELECT * FROM servers WHERE id = ?", (server_id,)).fetchone()
    return admin_server(row)


@app.delete("/api/v1/admin/servers/{server_id}", status_code=status.HTTP_204_NO_CONTENT)
def delete_server(server_id: str, _: dict = Depends(admin_claims)) -> Response:
    with database() as conn:
        cursor = conn.execute("DELETE FROM servers WHERE id = ?", (server_id,))
        if cursor.rowcount == 0:
            raise HTTPException(status_code=404, detail="Server not found")
    return Response(status_code=status.HTTP_204_NO_CONTENT)


@app.get("/api/v1/home-content")
def public_home_content() -> dict:
    now = utc_now()
    with database() as conn:
        rows = conn.execute("""SELECT id, message FROM announcements
            WHERE enabled = 1 ORDER BY sort_order ASC, updated_at DESC""").fetchall()
    return {"announcements": [dict(row) for row in rows]}


@app.get("/api/v1/admin/home-content")
def admin_home_content(_: dict = Depends(admin_claims)) -> dict:
    with database() as conn:
        rows = conn.execute("SELECT * FROM announcements ORDER BY sort_order ASC, updated_at DESC").fetchall()
    return {"announcements": [dict(row) for row in rows]}


@app.post("/api/v1/admin/home-content/announcements", status_code=status.HTTP_201_CREATED)
def create_announcement(payload: AnnouncementInput, _: dict = Depends(admin_claims)) -> dict:
    item_id = secrets.token_urlsafe(12)
    with database() as conn:
        conn.execute("""INSERT INTO announcements (id, message, enabled, sort_order, updated_at)
            VALUES (?, ?, ?, ?, ?)""",
            (item_id, payload.message, int(payload.enabled), payload.sort_order, utc_now()))
        row = conn.execute("SELECT * FROM announcements WHERE id = ?", (item_id,)).fetchone()
    return dict(row)


@app.put("/api/v1/admin/home-content/announcements/{item_id}")
def update_announcement(item_id: str, payload: AnnouncementInput, _: dict = Depends(admin_claims)) -> dict:
    with database() as conn:
        cursor = conn.execute("""UPDATE announcements SET message = ?, enabled = ?, sort_order = ?, updated_at = ?
            WHERE id = ?""",
            (payload.message, int(payload.enabled), payload.sort_order, utc_now(), item_id))
        if cursor.rowcount == 0:
            raise HTTPException(status_code=404, detail="Announcement not found")
        row = conn.execute("SELECT * FROM announcements WHERE id = ?", (item_id,)).fetchone()
    return dict(row)


@app.delete("/api/v1/admin/home-content/announcements/{item_id}", status_code=status.HTTP_204_NO_CONTENT)
def delete_announcement(item_id: str, _: dict = Depends(admin_claims)) -> Response:
    with database() as conn:
        cursor = conn.execute("DELETE FROM announcements WHERE id = ?", (item_id,))
        if cursor.rowcount == 0:
            raise HTTPException(status_code=404, detail="Announcement not found")
    return Response(status_code=status.HTTP_204_NO_CONTENT)


@app.get("/admin", include_in_schema=False)
def admin_page() -> FileResponse:
    return FileResponse(APP_DIR / "admin.html", headers={"Cache-Control": "no-store"})
client_auth = install_profile_delivery(
    app,
    database=database,
    admin_claims=admin_claims,
    jwt_secret=JWT_SECRET,
    issuer=TOKEN_ISSUER,
    algorithm=ALGORITHM,
)
install_vox_routes(app, require_client=client_auth)
