# Phase 08 — Xray TUN candidate static audit
Date: 2026-11-25. Candidate: `mynovavpnproxy1/flutter_v2ray_client`, package version 3.5.0. Static source review only; no binary execution, build, or traffic test.

## Packaging and provenance
- `pubspec.yaml` declares version 3.5.0 and Android plugin class `dev.amirzr.flutter_v2ray_client.FlutterV2rayPlugin`.
- `android/build.gradle` declares `implementation(name: "libv2ray", ext: "aar")`, resolved from the plugin `libs` directory.
- Top-level `LICENSE` is MIT, copyright 2025 Amir Ziari.
- `CHANGELOG.md` claims the 3.5.0 Android package embeds Xray v26.9.9.
- The checked-in text does not identify the AAR's exact source commit/build recipe, complete native dependency notices, or reproducible provenance. The repository MIT license alone is insufficient to approve redistribution of the AAR and embedded components.

## Upstream licensing evidence discovered

The plugin Java code imports the `libv2ray` API and uses `Libv2ray.useProtector`, `CoreController.startLoop`, and related interfaces. The upstream `2dust/AndroidLibXrayLite` source exposes the corresponding Android wrapper API and documents building its AAR with `gomobile bind`. At inspected upstream commit `b5a377087e74eaa34e86718710b04c50f4b767f5`:
- `LICENSE` declares **GNU LGPL v3** for AndroidLibXrayLite.
- `go.mod` depends on `github.com/xtls/xray-core` at `v1.260327.1-0.20261109052709-676eaf66f8f0`.
- The corresponding Xray-core repository license is **Mozilla Public License 2.0**.

The plugin's top-level MIT license does not replace licenses of linked native components. The API/source lineage strongly indicates that these obligations must be investigated for the bundled AAR, but the exact AAR build provenance is still unestablished: no pinned AndroidLibXrayLite commit, build log, artifact hash-to-source attestation, or complete notices are included with the candidate. Do not make a final redistribution decision until the exact AAR source/version and all bundled dependency notices are verified. Obtain legal review of LGPLv3 obligations before a closed-source/ad-supported APK distribution decision.

References:
- AndroidLibXrayLite source/build README: https://github.com/2dust/AndroidLibXrayLite/tree/b5a377087e74eaa34e86718710b04c50f4b767f5
- AndroidLibXrayLite LGPLv3 license: https://github.com/2dust/AndroidLibXrayLite/blob/b5a377087e74eaa34e86718710b04c50f4b767f5/LICENSE
- AndroidLibXrayLite dependency manifest: https://github.com/2dust/AndroidLibXrayLite/blob/b5a377087e74eaa34e86718710b04c50f4b767f5/go.mod
- Xray-core MPL-2.0 license: https://github.com/XTLS/Xray-core/blob/5d8b20239ff6f5ba29a5d24124126a05c8311fcd/LICENSE

## Confirmed architecture
`V2rayVPNService` obtains VPN consent, creates a TUN through `VpnService.Builder`, injects a TUN inbound via `Utilities.ensureTunInbound`, and passes `mInterface.getFd()` to `V2rayCoreManager.startCore(config, tunFd)`. The manager invokes `coreController.startLoop(config, tunFd)`. This is a direct native TUN path, without a separate tun2socks bridge in the inspected service path.

## Critical findings

### C-01 — fail-open socket protection
`V2rayCoreManager.setUpListener` registers `Libv2ray.useProtector`. If `v2rayServicesListener == null`, the callback returns `true`. A missing Android protector is therefore treated as success. NOVA must fail closed: missing listener, exception, or `VpnService.protect(fd) == false` must reject the socket/connection.

### C-02 — CONNECTED without data-plane verification
After `coreController.startLoop(config, tunFd)` returns, the manager immediately sets `V2RAY_STATE = V2RAY_CONNECTED`. The service checks only `isV2rayCoreRunning()`. Neither proves that DNS, TCP, UDP, IPv4, or IPv6 traffic traverses the tunnel. NOVA must remain VERIFYING until an end-to-end probe through TUN succeeds.

### C-03 — bypass-subnet API naming is ambiguous (not confirmed as a routing bug)
In `establishVpnInterface`, an empty `BYPASS_SUBNETS` adds IPv4 default route `0.0.0.0/0`; a non-empty list adds each supplied prefix as a VPN route. Android VPN routes include matching traffic in the VPN. The plugin README's "Bypass LAN Traffic" example supplies a list of public IPv4 ranges that deliberately omits private/LAN ranges, so adding those prefixes as VPN routes is consistent with an include-route strategy that leaves omitted LAN prefixes outside the VPN. However, the Dart API documentation calls the parameter "subnets to bypass the VPN", which conflicts with the actual include-route behavior. Do not label this a confirmed bug; rename/document the contract or add an explicit route mode and tests before exposing it in NOVA. The current NOVA caller passes null, so it uses the IPv4 default route.

### C-04 — IPv6 is sinkholed, not tunneled
The service adds a synthetic IPv6 address and `::/0` route, with a comment describing a sinkhole. This may prevent physical IPv6 bypass but does not provide IPv6 connectivity through the core. NOVA must explicitly choose fully tunneled IPv6 or intentionally disabled IPv6 and test for leaks.

### C-05 — DNS policy has a hard-coded fallback
The service extracts literal IP DNS entries from config and otherwise adds `1.1.1.1` and `8.8.8.8`. This is not a validated profile DNS policy. NOVA should route configured DNS through TUN and test that failure cannot trigger physical-network fallback.

### C-06 — lifecycle/cleanup
The candidate marks CONNECTED before a data-plane probe and uses multiple cleanup paths, including direct `onDestroy()` calls. NOVA needs serialized start/stop/revoke/network-change transitions, one idempotent cleanup path, and must stop native use of the TUN FD before closing it.

## Decision
**Not approved for direct integration or redistribution.** It is a useful architectural reference for Android TUN FD -> native core, but fails NOVA's fail-closed and verified-connected requirements; bypass-subnet behavior needs correction; and native AAR provenance/license remains unproven. Do not copy the current service/manager implementation into NOVA.

## Evidence files inspected
- `pubspec.yaml`, `LICENSE`, `android/build.gradle`, `CHANGELOG.md`
- `FlutterV2rayPlugin.java`, `v2ray/V2rayController.java`
- `v2ray/services/V2rayVPNService.java`
- `v2ray/core/V2rayCoreManager.java`
- `v2ray/interfaces/V2rayServicesListener.java`

## Next
1. Verify AAR source, exact core commit, Go build recipe, dependency notices, and redistribution terms.
2. Identify the actual NOVA application repository/integration target before adding runtime code.
3. Implement NOVA-owned fail-closed protection, serialized service lifecycle, and post-start data-plane verification.
4. Resolve bypass route semantics and explicit IPv6/DNS policy.
5. Build a minimal TUN harness and run real IPv4/TCP, DNS, UDP, IPv6 policy, reconnect, and leak tests.
