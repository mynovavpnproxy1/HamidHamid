# Nova Engine — Engineering Log

## Project objective
Build an independent Android VPN engine for NovaVPN. The primary acceptance criteria are real packet forwarding, high throughput, low latency, stable reconnects, and measurable performance. A UI "Connected" state alone is not evidence of a working tunnel.

## Working rules
- Implement independently; do not copy proprietary JumpJumpVPN code or native binaries.
- Reuse third-party components only after checking their licenses and Android/ABI compatibility.
- Do not claim a build, commit, connection, or performance result without direct evidence.
- Keep each phase documented with source references, decisions, tests, and commit identifiers.
- Do not overwrite or delete existing user files without explicit approval.

## Phase 1 — JumpJumpVPN architecture reconnaissance

Reference repository: https://github.com/mynovavpnproxy1/Jump
Observed source revision: `953de72c84a6605844795b49233bd6b7cc35715c`

### Confirmed observations
1. Android VPN service class:
   `JumpJumpVPN_v3.5.2(352)_src (1)/smali/app/jumpjumpvpn/jumpjumpvpn/vpn/service/V2RayVpnService.smali`
   - Extends Android `VpnService`.
   - Loads native library `hev-socks5-tunnel`.
   - Declares native start/stop entry points `TProxyStartService(String, int)` and `TProxyStopService()`.
   - Builds an Android VPN interface and stores a `ParcelFileDescriptor`.
   - Calls `Xvpnmobilesdk.initProxyService()`, `initProxyConnector()`, and `initNetDetectService()`.
   - Implements Android VPN socket protection through `VpnService.protect(int)`.

2. Go/JNI SDK bridge:
   `JumpJumpVPN_v3.5.2(352)_src (1)/smali_classes5/xvpnmobilesdk/Xvpnmobilesdk.smali`
   - Loads its native implementation through `go.Seq.touch()` and native `_init()`.
   - Exposes native proxy service, proxy connector, proxy prober, API config, network detection, traffic statistics, and logging methods.
   - This confirms a Go/JNI boundary, but does not reveal the complete Go implementation or prove which protocol cores are embedded.

3. Tunnel architecture hypothesis (not yet fully proven):
   Android `VpnService` / TUN ↔ native tunnel bridge ↔ local SOCKS5 endpoint ↔ proxy core.
   The presence of `hev-socks5-tunnel` and TProxy native entry points supports this direction. Exact socket handoff, port, routing details, and protocol implementation still require tracing.

### Important unknowns
- Exact SOCKS5 bind address and port.
- Exact TUN file-descriptor handoff and native TProxy configuration.
- Embedded protocol implementations and supported configuration formats.
- Native library ABI coverage and licensing.
- Whether the observed MTU and routing choices are adaptive or hard-coded.
- Measured throughput, latency, packet loss, battery use, and reconnect behavior.

### Engineering decisions
- Treat Jump as a behavioral/architectural reference only.
- Do not copy `libgojni.so`, `libhev-socks5-tunnel.so`, SDK classes, or other proprietary assets into Nova.
- Evaluate clean, licensed components for Nova's own TUN-to-proxy data path.
- Optimize based on repeatable benchmarks, not guessed MTU values or marketing claims.

## Phase 2 — Next tasks
1. Trace all call sites and arguments around `TProxyStartService`, VPN builder setup, and file-descriptor lifecycle.
2. Identify the exact local SOCKS5 endpoint and native configuration format.
3. Inspect native libraries and bundled metadata only to map interfaces/dependencies; do not reuse binaries without license clearance.
4. Inspect the Nova Android repository and map its existing `VpnService`, native/JNI, and configuration layers.
5. Select a license-compatible engine architecture and define an end-to-end traffic test before implementation.

## Evidence
- Jump service source: https://github.com/mynovavpnproxy1/Jump/blob/953de72c84a6605844795b49233bd6b7cc35715c/JumpJumpVPN_v3.5.2(352)_src%20(1)/smali/app/jumpjumpvpn/jumpjumpvpn/vpn/service/V2RayVpnService.smali
- Jump Go/JNI API surface: https://github.com/mynovavpnproxy1/Jump/blob/953de72c84a6605844795b49233bd6b7cc35715c/JumpJumpVPN_v3.5.2(352)_src%20(1)/smali_classes5/xvpnmobilesdk/Xvpnmobilesdk.smali

## Status
Phase 1 reconnaissance: partial; key service and JNI boundary identified.
No Nova engine code has been implemented yet. No APK build or real traffic test has been performed.

## Latest verified progress — 2026-11-24
- Phase 05 traced the Android/Flutter connector argument handoff through SharedPreferences into the Go/JNI `proxyConnectorStart` call.
- The original Flutter/Dart producer and exact connector-options schema remain unknown.
- Detailed evidence: [PHASE-05-CONNECTOR-INPUT-TRACE.md](PHASE-05-CONNECTOR-INPUT-TRACE.md).
- Ongoing milestone register and next-action queue: [PROJECT_STATUS.md](PROJECT_STATUS.md).
- Open-source versus closed-source distribution remains deferred until the engine and app are complete and release preparation begins.

## Phase 06 — Xray native TUN candidate found (2026-11-24)
Reviewed the account-accessible `mynovavpnproxy1/flutter_v2ray_client` repository. Its Android VPN service establishes a `VpnService` TUN interface and passes the TUN FD directly to Xray's `CoreController.startLoop(config, tunFd)`, using an Xray `tun` inbound. This is a potentially simpler data path than the Jump TUN-to-SOCKS bridge.

Source review also found risks that Nova must avoid:
- Native socket protection is fail-open when the callback listener is missing.
- The manager marks the state CONNECTED after core startup, without independently proving user traffic.
- The plugin's MIT license does not by itself establish redistribution rights for the bundled `libv2ray.aar` and all native dependencies.

This candidate is documented but not approved or integrated. The AAR's exact provenance/license must be checked, and the active Nova app repository must be located before implementation.

Detailed report: [PHASE-06-XRAY-TUN-CANDIDATE.md](PHASE-06-XRAY-TUN-CANDIDATE.md).

## Phase 05 — expanded connector input trace (2026-11-25)

The Jump Android method-channel plugin's `connect` branch was re-read at source revision `953de72c84a6605844795b49233bd6b7cc35715c`. It accepts and persists a wider request than the four connector fields previously recorded:
- Required connector/request values: `connectReqID`, `socksPort`, `connectorStartOptions`, `connectorStartId`.
- Routing controls: `bypass` and optional `bypassApps`; the app list is converted to a set and persisted under preference key `passApps`.
- Network/TLS controls: `preferredIps`, `httpHeaders`, `globalTlsFingerprint`, `httpProxyUrl`.
- Diagnostic controls include `debug` and log/file-related values.

The VPN manager reads the connector ID/options and request ID, applies preferred IPs, HTTP headers, TLS fingerprint, and optional HTTP proxy URL through native SDK setters, then calls `proxyConnectorStart(connectorStartId, callback, connectorStartOptions)`. The connector options remain an opaque string in the Android layer.

A separate `apiConfigLoaderStart` method-channel call passes `startID/optionsJson` into the native API config loader and returns a start acknowledgment immediately. Its callback later emits a separate `APICONFIGLOADERRESULT` event. No direct dataflow from this result to connector ID/options has been proven.

The SDK also exposes `proxyServiceGetActiveProxyNodeChannel`, `proxyServiceGetProxyNodeChannels`, `proxyServiceSetActiveProxyNodeChannel`, and `proxyServiceGetCoreConfig`. Android event handlers query active/all node channels and set the active channel. This confirms a native node-channel abstraction, but its relationship to `proxyConnectorStart` and its JSON schema remain unknown.

Evidence paths:
- `smali/app/jumpjumpvpn/jumpjumpvpn/xvpn_core/XvpnCorePlugin.smali`
- `smali/app/jumpjumpvpn/jumpjumpvpn/xvpn_core/XvpnCorePlugin$r2.smali`
- `smali/app/jumpjumpvpn/jumpjumpvpn/vpn/service/i.smali`
- `smali/app/jumpjumpvpn/jumpjumpvpn/vpn/service/i$a.smali`
- `smali/app/jumpjumpvpn/jumpjumpvpn/vpn/service/i$c$b.smali`
- `smali/app/jumpjumpvpn/jumpjumpvpn/vpn/service/i$a$d.smali`
- `smali_classes5/xvpnmobilesdk/Xvpnmobilesdk.smali`
- `smali_classes5/xvpnmobilesdk/ProxyConnectorSupportSet.smali`
- `smali_classes5/xvpnmobilesdk/ProxyServiceSupportSet.smali`

Phase 05 remains partial. The Flutter AOT producer, connector-options schema, config-loader dataflow, native core internals, and real packet forwarding remain unverified. No proprietary Jump code/binaries were copied; no Nova engine code, APK, or traffic test was produced in this research step.

## Next engineering actions
1. Trace Android event handling for `APICONFIGLOADERRESULT` and node-channel responses, including any JSON/model parsing.
2. Inspect Flutter AOT string/asset clues for method-channel and profile terminology; treat strings as leads, not proof of call flow.
3. Verify provenance and redistribution licenses for the Xray AAR candidate.
4. Define Nova's independent, versioned profile and connection-request schema before writing the TUN-to-core adapter.
5. Build a minimal independently authored TUN proof of concept only after the engine/dependency choice is cleared.
6. Prove TCP, DNS, UDP, IPv4/IPv6, reconnect and socket-protection behavior with real packet tests.


## Phase 05 — event/result and node-selection bridge (2026-11-25)

Further inspection of the Jump Android wrappers at revision `953de72c84a6605844795b49233bd6b7cc35715c` established the following:

1. The native API config-loader callback interface declares `loadFinished(String, boolean, String)` and `loadFirebaseRemoteConfig(...)`. Android's `XvpnCorePlugin.loadFinished` posts the third string argument to the main Looper; the Runnable invokes `XvpnCorePlugin.m(String)`, which publishes a non-null value as `APICONFIGLOADERRESULT`.
2. The EventChannel sink in `xvpn_core/o.smali` receives a map containing integer `event` and string `content`. The event enum maps `PROXYNODECHANNEL` to 7 and `APICONFIGLOADERRESULT` to 10. This is only the envelope; the content string remains opaque.
3. The VPN service invokes `proxyServiceGetActiveProxyNodeChannel()` and `proxyServiceGetProxyNodeChannels()` and logs the returned strings. Separate node-selection handlers read the Intent extra `nodeID` and pass it to `proxyServiceSetActiveProxyNodeChannel(String)`; the first-open/timer selection path also sets a stored node ID.
4. The native SDK also declares `proxyServiceGetCoreConfig()`, but no Android callsite or returned schema has been established in this pass.

These findings confirm a separate proxy-service node-channel interface and an asynchronous API-config-loader event bridge. They do not prove that the API loader's result becomes connector options, nor that node IDs are connector IDs. The actual native-returned data formats remain unknown.

Evidence files added to the inspection list:
- `smali/app/jumpjumpvpn/jumpjumpvpn/xvpn_core/d.smali`
- `smali/app/jumpjumpvpn/jumpjumpvpn/xvpn_core/o.smali`
- `smali/app/jumpjumpvpn/jumpjumpvpn/xvpn_core/XvpnCorePlugin$mMsgReceiver$1.smali`
- `smali/app/jumpjumpvpn/jumpjumpvpn/vpn/service/i$a.smali`
- `smali/app/jumpjumpvpn/jumpjumpvpn/vpn/service/i$a$b.smali`
- `smali/app/jumpjumpvpn/jumpjumpvpn/vpn/service/i$a$d.smali`
- `smali_classes5/xvpnmobilesdk/ApiConfigLoaderSupportSet.smali`

Next: inspect Dart AOT consumers of event IDs 7/10 and the source of persisted `nodeID`; recover native JSON schema only from actual samples or upstream native documentation. Keep the connector-options schema unresolved until evidence exists.


### Node-selection handoff update — 2026-11-25
Newly verified Android-side trace: service message type 5 reads `mainNodeID`, stores it in static in-memory field `i.q` through `i.A(String)`, then calls `r0()`. The first-open path reads that field via `i.f()` and, when non-empty, invokes `proxyServiceSetActiveProxyNodeChannel(String)`. The inspected path does not show SharedPreferences persistence for `mainNodeID`. Separately, activity message type 26 carries `nodeID` to the service; the service reads that extra and directly calls the same native node-channel setter. This remains a separate proxy-service path; no relation to connector ID/options is proven. See Phase 05, section 12.

### Flutter bridge findings — 2026-11-25
- Method-channel `keepConnectTask` accepts a String argument in the Android plugin coroutine, sends it as `mainNodeID` in service message type 5, and the service stores it in memory before the first-open native active-node setter. The Dart/AOT caller remains opaque.
- Service broadcast keys 29 and 32 each carry a `node` String and are forwarded to Flutter as `PROXYNODECHANNEL` event 7. The payload remains opaque at the Java layer.
- API config loader result is event 10 and remains a separate opaque String event. No verified dataflow connects it to node-channel data or connector options.
- These traces describe the reference app only; no reference native engine code was copied or executed.

### Phase 07 — NOVA engine contract (2026-11-25)
Created `PHASE-07-NOVA-ENGINE-CONTRACT.md` as the engine-neutral implementation baseline. It defines a versioned normalized profile envelope, immutable connection request, core adapter API, Android service state machine, fail-closed socket protection, DNS/IPv4/IPv6 routing rules, and release verification gates. It does not approve a core or claim implementation. The reference app's `keepConnectTask(String)` -> `mainNodeID` -> service type 5 path and event 7 node-channel forwarding are now documented in Phase 05. Candidate Xray AAR provenance remains unresolved; no candidate integration was performed.

### Phase 08 — Xray candidate static audit (2026-11-25)
Audited the exact Android source paths in the pinned `flutter_v2ray_client` 3.5.0 candidate. Findings: the native protector returned true when its service listener was absent; `startCore()` set CONNECTED immediately after `startLoop()` without an end-to-end TUN probe; non-empty `BYPASS_SUBNETS` are added as VPN routes; the README example uses public prefixes as an include-route list, so the Dart parameter description is ambiguous rather than a confirmed routing bug; IPv6 was sinkholed rather than tunneled; DNS fell back to hard-coded public resolvers; and native AAR source/build provenance and redistribution notices were not established by the top-level MIT license. The first issue was patched in the owned fork and pinned into the app; the remaining issues are not fixed. See `PHASE-08-XRAY-CANDIDATE-AUDIT.md` and `PHASE-07-NOVA-ENGINE-CONTRACT.md`.

### Native Xray license-chain finding — 2026-11-25
The upstream AndroidLibXrayLite source/API lineage used by the candidate declares LGPL-3.0; its inspected `go.mod` pins an Xray-core pseudo-version whose repository license is MPL-2.0. The plugin repository's top-level MIT license does not settle the licenses of the bundled AAR and native dependencies. Exact AAR source/build provenance is still missing, so distribution approval is blocked pending provenance, notices, and legal review. See `PHASE-08-XRAY-CANDIDATE-AUDIT.md`.