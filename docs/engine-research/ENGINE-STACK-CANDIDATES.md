# Nova Engine — Independent stack candidates and license gate

Research date: 2026-11-24

## Decision objective

Select an independently maintainable Android VPN data plane for Nova Engine, prioritizing measured throughput, low latency, stable reconnects, UDP/DNS correctness, low battery/CPU use, and a license compatible with the intended Nova distribution.

No Jump/XVPN native SDK or binary is a dependency candidate. The Jump source remains a behavioral reference only.

## Candidate components

### 1. HevSocks5Tunnel — TUN-to-SOCKS transport adapter

Upstream: https://github.com/heiher/hev-socks5-tunnel
License: MIT (verify and preserve the license and copyright notice for the exact pinned release and all bundled third-party components).

Documented capabilities:
- Android support and native Android build path.
- IPv4/IPv6.
- TCP forwarding.
- UDP forwarding, including UDP-in-UDP and UDP-in-TCP modes.
- A documented JNI/AAR interface in the upstream README.

Role in Nova: candidate TUN-to-local-SOCKS adapter only. It is not a VLESS, WireGuard, WARP, or MASQUE protocol engine. It requires a separate local SOCKS5-capable engine. UDP behavior must be tested against the selected upstream proxy core and real networks.

Sources:
- https://github.com/heiher/hev-socks5-tunnel
- https://github.com/heiher/hev-socks5-tunnel/blob/main/LICENSE

### 2. Xray-core — VLESS-oriented proxy engine candidate

Upstream: https://github.com/XTLS/Xray-core
License shown by upstream: Mozilla Public License 2.0 (MPL-2.0).

Role in Nova: candidate for VLESS and related proxy protocols. Its MPL-2.0 obligations, modifications to covered files, notices, and distribution model must be reviewed before integration. This research does not establish Android embedding readiness, exact current protocol feature parity, or performance on the target devices.

Sources:
- https://github.com/XTLS/Xray-core
- https://github.com/XTLS/Xray-core/blob/main/LICENSE

### 3. WireGuard Android tunnel library / wireguard-go

Upstream mirror: https://github.com/WireGuard/wireguard-android
License identifiers in upstream Android backend source: Apache-2.0.
The upstream README documents the tunnel library as an embeddable Maven Central dependency and describes userspace fallback through wireguard-go.

Role in Nova: candidate for a dedicated WireGuard data path, including WARP profiles only where the actual profile is WireGuard-compatible. Cloudflare WARP must not be assumed to be interchangeable with every WireGuard configuration; account/profile provisioning, endpoint, keys, allowed IPs, DNS, and policy must be handled explicitly.

Sources:
- https://github.com/WireGuard/wireguard-android
- https://github.com/WireGuard/wireguard-android/blob/master/tunnel/src/main/java/com/wireguard/android/backend/GoBackend.java
- https://github.com/WireGuard/wireguard-android/blob/master/README.md

### 4. sing-box — broad protocol coverage candidate, with a major license constraint

Upstream: https://github.com/SagerNet/sing-box
License shown by upstream: GNU GPL version 3 or later (GPL-3.0-or-later). The upstream license also restricts derivative works from using the sing-box name or implying association without consent.

Official documentation lists a broad set of outbound protocols, including VLESS and WireGuard. Its endpoint documentation lists WireGuard and MASQUE client/server endpoints. This makes it a technically broad candidate for a unified engine, but its GPL obligations may be incompatible with a closed-source Nova app unless Nova is distributed in a GPL-compliant way or a separate licensing arrangement is obtained. The app's intended source-distribution model must be settled before using it.

Sources:
- https://github.com/SagerNet/sing-box
- https://github.com/SagerNet/sing-box/blob/dev/LICENSE
- https://sing-box.sagernet.org/configuration/endpoint/
- https://sing-box.sagernet.org/configuration/outbound/

## Preliminary architecture options

### Option A — modular, permissive-license-oriented

- Android `VpnService` owns the TUN descriptor and lifecycle.
- HevSocks5Tunnel handles TUN-to-local-SOCKS forwarding.
- Xray-core handles VLESS-compatible proxy sessions behind a local SOCKS interface.
- WireGuard Android tunnel library handles WireGuard sessions through a dedicated backend.
- Shared profile schema, DNS policy, route policy, health checks, telemetry, and state machine are implemented by Nova.

Advantages: clear separation of protocol backends; candidate components have MIT/MPL-2.0/Apache-2.0 licenses rather than one GPL-3.0 application core.

Risks: more integration work; multiple TUN/data-path backends can complicate routing, service ownership, DNS, and lifecycle. A common SOCKS bridge is suitable for some proxy protocols but not necessarily the best path for WireGuard. MASQUE remains unresolved in this option.

### Option B — sing-box-centered

- sing-box supplies multiple proxy protocols and endpoint types, including VLESS, WireGuard, and documented MASQUE endpoints.
- Android `VpnService` integration and platform-specific TUN handling must be integrated or adapted from an independently reviewed implementation.

Advantages: fewer protocol-specific backends and a common configuration model.

Risks: GPL-3.0-or-later distribution obligations; Android integration and packaging; exact supported MASQUE/WARP profile semantics; binary size and performance. Must not copy the upstream Android app's branding or imply affiliation.

## Current recommendation

Do not commit to either architecture yet. First decide whether Nova will be open-source under GPL-compatible terms or whether the Android app must remain closed-source. That is a gating requirement, not a technical detail.

For a first measurable prototype, benchmark HevSocks5Tunnel with a simple local SOCKS5 test server, then evaluate Xray-core as the VLESS backend and the WireGuard tunnel library separately. Do not combine all engines until each path independently passes correctness and performance tests.

MASQUE is an explicit unresolved requirement. If MASQUE must ship in the first release, the sing-box option currently has the clearest official protocol documentation in this candidate set, but the license decision must be resolved first.

## Required benchmark plan

Run on the same Android device, OS version, network, remote region, and test duration. Record:
- median and p95 RTT to a fixed target;
- sustained TCP download and upload throughput;
- UDP throughput, loss, and jitter;
- DNS lookup latency and leak behavior;
- time to first successful request after connect;
- cold connect, warm reconnect, and network handover recovery;
- CPU use, memory, battery drain, and thermal throttling;
- IPv4/IPv6 behavior and per-app routing correctness.

Every test must compare direct baseline, adapter-only baseline where meaningful, and full tunnel path. A successful TUN establishment or connector callback is not a traffic success.

## Status

Candidate survey complete at documentation level only. No component has been integrated, built, or performance-tested in Nova. Exact dependency versions, transitive licenses, Android ABI coverage, build reproducibility, security posture, and current protocol support must be verified before pinning dependencies.
