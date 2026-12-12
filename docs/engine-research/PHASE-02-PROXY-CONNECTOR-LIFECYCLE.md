# Phase 02 — Proxy connector lifecycle and socket protection

Date: 2026-11-24

## Scope

Static inspection of the Jump source at revision `953de72c84a6605844795b49233bd6b7cc35715c`, focused on the Java/Smali interface around its Go-backed SDK. This documents observable API boundaries, not the private implementation inside the native library.

## Confirmed SDK boundary

`xvpnmobilesdk/Xvpnmobilesdk.smali` declares native methods and loads the Go binding through `go/Seq.touch()` followed by `Xvpnmobilesdk._init()`.

Relevant native API surface includes:

- `initProxyService()`, `initProxyConnector()`, `initNetDetectService()`
- `proxyServiceStart(ProxyServiceSupportSet, String)`
- `proxyConnectorStart(String, ProxyConnectorSupportSet, String)`
- `proxyConnectorIsRunning()`, `proxyConnectorGetResult()`, `proxyConnectorWait()`, `proxyConnectorStop()`
- proxy-service methods for active node/channel selection, core config, traffic summaries, per-channel traffic, network status and stop.
- `getCoreVersion()` and `getGitCommit()` expose native build identity, but their returned values were not observed here.

This confirms that the principal proxy service and connector logic is inside a Go/JNI native component. The Smali declarations do not disclose its internal protocol engine or prove which protocols are supported.

## Confirmed connector startup flow

The service manager reads connector startup parameters from shared preferences, including:

- `connectorStartOptions`
- `connectorStartId`
- `httpHeaders`
- optional TLS fingerprint and HTTP proxy URL settings
- CDN preferred IP settings

It then calls:

`proxyConnectorStart(connectorConfig, callback, connectorStartOptions)`

The first string argument is held in the manager's `l` field; the third is the stored `connectorStartOptions` string. The exact schema/meaning of the first string and options requires tracing their producers and native documentation; do not assume a format.

The callback implementation `i$b` implements `ProxyConnectorSupportSet`. Its `connectFinished(startId, success, result)` callback distinguishes success from failure and updates the app's connection state. The callback logs that connector completion occurred; this alone does not prove end-user traffic works.

## Critical socket-protection callback

`ProxyConnectorSupportSet` includes:

- `fdConnProtect(long fd): boolean`
- `connectFinished(String, boolean, String)`
- `networkStatusChanged(long)`
- `shutdown(long)`
- `logOutput(String)`

The app's `fdConnProtect(long)` implementation converts the descriptor to an integer and delegates to its service interface, which is the Android `VpnService.protect(int)` path. This is an essential anti-loop mechanism: outbound sockets used by the proxy core must bypass the VPN TUN, or they can be routed back into the tunnel recursively.

If the service reference is unavailable, the callback currently returns true; this behavior is a risk to review in an independent design. Nova Engine should fail closed or explicitly report protection failure rather than silently assuming success.

## Initialization sequence confirmed

The VPN service initializes the native proxy service, proxy connector, and network detection service before the manager starts the connector. The TUN interface is separately established and handed to the native TProxy bridge as documented in Phase 01.

The source evidence indicates two cooperating native roles:
1. hev-socks5-tunnel: TUN-to-local-SOCKS adapter.
2. Go/JNI SDK: proxy service/connector and related control plane.

The exact internal relationship between these roles, including whether the Go connector itself creates the local SOCKS listener, remains unconfirmed.

## Nova Engine implications

- Implement socket protection as a mandatory callback/API and test it under Wi-Fi/mobile network changes.
- Keep connector readiness separate from VPN interface readiness.
- Treat a connector success callback as a control-plane signal only; verify real TCP and UDP data-plane traffic independently.
- Define a documented, versioned config schema for node profiles and connector options instead of opaque unvalidated strings.
- Expose lifecycle states: TUN_ESTABLISHED, BRIDGE_READY, CORE_STARTING, CORE_CONNECTED, TRAFFIC_VERIFIED, FAILED.
- Never report CONNECTED solely because a callback returned success.
- Select a separately licensed Go/Rust/native core and TUN adapter; do not reuse Jump's native SDK or binaries without license clearance.

## Open questions

- Trace the producer of the connector config string (`i.l`) and how a selected node is converted into it.
- Trace where `connectorStartOptions` and `socksPort` originate in the app's method-channel API.
- Inspect `ProxyServiceSupportSet` and its callbacks to understand traffic reporting and network state.
- Inspect native library metadata/dependency notices and identify license-compatible alternatives.
- Determine whether the connector and proxy service are started independently or one controls the other.

## Status

Phase 02: **Java/Smali SDK boundary and socket-protection contract mapped**.

Not completed: native Go implementation identity, connector config schema, runtime traffic tests, performance tests, Nova code, APK build.
