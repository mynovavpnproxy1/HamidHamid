# Phase 07 — NOVA engine contract and implementation boundary

**Status:** design baseline; not yet implemented or runtime-tested  
**Date:** 2026-11-25  
**Scope:** define a vendor-neutral contract between the Android VPN service, profile repository, and replaceable tunnel core. This is a NOVA design, not a claim about the reference app's opaque native schemas.

## 1. Design constraints

1. Android `VpnService` owns user consent, TUN establishment, foreground-service lifecycle, and Android socket protection.
2. The protocol core is an adapter behind a stable interface. UI and backend code must not call native core APIs directly.
3. A connection is not `CONNECTED` merely because a native start call returned. It becomes `CONNECTED` only after the core reports readiness and the service observes a successful end-to-end probe through the tunnel.
4. Socket protection is fail-closed: if `VpnService.protect(fd)` cannot be invoked or returns false, the socket must not be allowed to proceed.
5. Secrets and full connection URIs must never be written to logs, analytics, crash reports, or plaintext preferences.
6. Profile parsing and validation happen before the TUN is brought up. Unsupported protocols or malformed fields fail before the service enters CONNECTING.
7. IPv4, IPv6, DNS, TCP, and UDP behavior must be explicit. No silent IPv6 leak or DNS fallback outside the tunnel is acceptable.
8. No engine dependency is approved by this document. Binary provenance, source version, license, ABI coverage, and reproducible build status must be verified before integration.

## 2. Versioned profile model

Canonical profile envelope (JSON):

```json
{
  "schemaVersion": 1,
  "id": "stable-profile-id",
  "name": "Display name",
  "protocol": "vless",
  "server": { "host": "vpn.example.net", "port": 443 },
  "transport": {
    "type": "ws",
    "path": "/tunnel",
    "hostHeader": "vpn.example.net",
    "tls": {
      "enabled": true,
      "serverName": "vpn.example.net",
      "allowInsecure": false,
      "fingerprint": "chrome"
    }
  },
  "authentication": { "credentialRef": "secure-store-key" },
  "routing": { "mode": "vpn", "bypassPackages": [] },
  "dns": { "mode": "tunnel", "servers": ["1.1.1.1"] },
  "metadata": { "source": "user|subscription|admin", "updatedAt": "ISO-8601" }
}
```

This is a normalized app-level envelope, not a wire format for any specific core. Protocol-specific fields belong in a validated, versioned protocol payload or adapter extension; do not overload the common envelope with undocumented keys.

Validation requirements:
- `schemaVersion` must be supported.
- `id` must be stable and unique within the profile store.
- `host` must be a valid hostname or IP literal; `port` must be 1–65535.
- TLS verification is enabled by default. `allowInsecure=true` is rejected for remotely supplied profiles unless an explicit, user-visible exception policy is added.
- Credentials are stored in Android Keystore-backed encrypted storage. The profile contains only a credential reference.
- Unknown required protocol/transport combinations are rejected, not guessed.
- Imported URI formats are parsed into this model and then re-serialized only through the selected engine adapter.

## 3. Connection request

A request is immutable for one attempt and receives a random request ID:

```json
{
  "requestId": "uuid",
  "profileId": "stable-profile-id",
  "tun": {
    "mtu": 1400,
    "ipv4Address": "10.77.0.2/32",
    "ipv6Address": "fd77::2/128",
    "routes": ["0.0.0.0/0", "::/0"]
  },
  "dnsPolicy": "tunnel",
  "appPolicy": { "mode": "all-except", "packages": [] },
  "network": { "allowMetered": true, "reconnectOnNetworkChange": true }
}
```

The Android service, not the UI, resolves the validated profile and credential reference. A request must not contain raw credentials, remote executable configuration, or arbitrary shell/native arguments.

## 4. Core adapter boundary

Required logical interface:
- `prepare(profile, request, callbacks)` — validate and prepare without claiming a tunnel is connected.
- `start(tunFd, protectSocket, callbacks)` — start packet processing against the established TUN.
- `stop(reason)` — stop idempotently and release native resources.
- `healthCheck()` — report core liveness and counters.
- `getDiagnostics()` — return redacted diagnostics only.

Callbacks/events:
- `onState(STARTING | READY | STOPPING | STOPPED | FAILED)`
- `onError(code, safeMessage)`
- `onLog(level, redactedMessage)`
- `onTraffic(txBytes, rxBytes)`
- `onProtectSocket(fd)` — must synchronously return success/failure; false means reject/fail closed.

The adapter must define FD ownership and thread affinity. It must not close the Android-owned TUN FD unless ownership transfer is explicit and tested. `stop()` must be safe after partial initialization and safe to call more than once.

## 5. Android service state machine

```text
DISCONNECTED
  -> PERMISSION_REQUIRED (if Android VPN consent absent)
  -> VALIDATING
  -> CONNECTING (TUN established; core starting)
  -> VERIFYING (core ready; probe via tunnel)
  -> CONNECTED (probe succeeded)
  -> DISCONNECTING
  -> DISCONNECTED

Any failure before CONNECTED -> FAILED -> cleanup -> DISCONNECTED
Network change while CONNECTED -> RECONNECTING -> VERIFYING -> CONNECTED
```

UI state is derived from service state; it is never the source of truth. A timeout in STARTING or VERIFYING is a failure. Stop and cleanup must close the TUN, stop the core, unregister callbacks, and remove foreground notification in a deterministic order.

## 6. Routing, DNS, and leak prevention

- Route all intended IPv4 and IPv6 traffic through TUN, or explicitly disable a family when the core cannot route it. Do not leave an unhandled default route.
- DNS requests must use configured tunnel DNS. A failed tunnel DNS lookup must not silently fall back to the physical network.
- Protect every core-owned outbound socket before connect. Missing callback, callback exception, or false return is fatal for that socket.
- App bypass policy must be applied to the Android VPN builder before establish; validate package names and handle missing packages deterministically.
- On network handover, rebuild protected sockets and verify tunnel probes before restoring CONNECTED.
- Kill-switch behavior is not claimed unless Android always-on/lockdown behavior is configured and tested separately.

## 7. Verification gates

No release candidate may pass on a native `start()` return alone.

| Gate | Required evidence |
|---|---|
| Static/profile | schema validation, malformed profile rejection, secret redaction |
| TUN lifecycle | establish, stop, repeated stop, partial-start cleanup, permission denial |
| Socket protection | protect true, false, exception, callback absent; all fail-closed cases verified |
| IPv4/TCP | DNS resolution and HTTPS request through tunnel; external IP equals expected egress |
| IPv6 | tunneled IPv6 test or explicit disabled-family behavior; no physical leak |
| UDP | DNS and representative UDP traffic through tunnel |
| Reconnect | Wi-Fi to mobile data, airplane mode, server loss, recovery |
| Security | TLS verification, no plaintext remote config, no credentials in logs |
| Stability | 30-minute and multi-hour soak, repeated connect/disconnect |
| Performance | median/p95 latency, throughput, packet loss/jitter, CPU, memory, battery, thermals |

Every test record includes device model, Android version, app/core build IDs, profile protocol/transport (redacted), network type, timestamp, expected result, observed result, and log reference.

## 8. Engine selection gate

Before choosing Xray, sing-box, a commercial SDK, or another core:
- identify the exact source repository and immutable version;
- obtain the complete source or vendor package and dependency tree;
- verify licenses for the core, native binaries, transitive libraries, and assets;
- verify arm64-v8a and armeabi-v7a (and any planned ABI) artifacts;
- inspect native socket protection and TUN FD semantics;
- confirm supported protocol/transport matrix;
- build from a clean environment and compare outputs;
- run the verification gates above.

The candidate `flutter_v2ray_client` AAR remains **not approved** until provenance and license of the bundled native artifact are established and the fail-open socket-protection behavior is corrected and tested.

## 9. Current implementation decision

The contract is deliberately engine-neutral. The JumpJump reference demonstrates a TUN + native SDK + local SOCKS bridge architecture, but its connector options and native implementation are opaque. The Xray candidate offers a direct TUN path, but its AAR provenance and protection behavior are unresolved. Selecting either now would create an avoidable integration and licensing risk.

**Next implementation sequence:** (1) audit candidate engine source/license and native API; (2) select one core; (3) implement Android service + adapter against this contract; (4) build a TUN harness; (5) complete real traffic and leak tests; (6) integrate with the NOVA UI.
