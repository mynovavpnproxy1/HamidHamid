# Phase 03 — Flutter connection request to native connector

Date: 2026-11-24

## Scope

Trace the Android/Flutter method-channel connection request, its persisted parameters, and the exact arguments passed to the native Go/JNI connector. This phase uses the uploaded Jump source snapshot only as an architectural reference. It does not copy its SDK, native libraries, or implementation into Nova Engine.

Source repository: https://github.com/mynovavpnproxy1/Jump
Source revision: 953de72c84a6605844795b49233bd6b7cc35715c
Relevant files:
- `smali/app/jumpjumpvpn/jumpjumpvpn/xvpn_core/XvpnCorePlugin.smali`
- `smali/app/jumpjumpvpn/jumpjumpvpn/vpn/service/i.smali`
- `smali_classes5/xvpnmobilesdk/Xvpnmobilesdk.smali`
- `smali_classes5/xvpnmobilesdk/ProxyConnectorSupportSet.smali`
- `smali_classes5/xvpnmobilesdk/ProxyServiceSupportSet.smali`

## Confirmed Flutter-to-Android request contract

The `XvpnCorePlugin` method-channel handler recognizes a `connect` call. Its argument map is read for at least these fields:

- `connectReqID` — integer request identifier.
- `socksPort` — integer local SOCKS port.
- `connectorStartOptions` — string passed onward as native connector options.
- `connectorStartId` — string persisted as the connector identifier.

The handler writes these values into the `xvpn_core` SharedPreferences store. The first three values are not evidence of a server profile schema. In particular, the source does not establish that `connectorStartOptions` contains the server configuration; it is only shown as an opaque string at this boundary.

## Confirmed service-to-native argument mapping

The VPN manager reads preferences from `xvpn_core`. In the connection startup path:

1. It reads `connectorStartOptions` into a local string variable.
2. It reads `connectorStartId` into another local string variable.
3. It assigns the value read from `connectorStartId` to the manager's static field `i.l`.
4. It configures global native settings, including:
   - `XRAY_LOCATION_ASSET`
   - `SINGBOX_LOCATION_ASSET`
   - preferred CDN IPs
   - HTTP headers
   - optional TLS fingerprint
   - optional HTTP proxy URL
5. It invokes:
   `proxyConnectorStart(i.l, ProxyConnectorSupportSet callback, connectorStartOptions)`

Therefore, the native call's first string argument is the persisted `connectorStartId`, and its third argument is `connectorStartOptions`. The log message `proxyConnectorStart success` is emitted after the call returns; it is not evidence that a remote tunnel is usable or that user traffic passes.

## Important architecture finding

The connector identifier and connector options are distinct from the VPN TUN/SOCKS bridge configuration. The app separately supplies `socksPort` to the Android connection flow, while the VPN service configures the TUN-to-SOCKS bridge and native proxy components.

The service also checks `proxyServiceIsRunning()` and `proxyConnectorIsRunning()` before starting another connector. This supports a lifecycle with independently managed proxy-service and proxy-connector states.

The native SDK exposes Go/JNI APIs and callback interfaces. The Java/Smali boundary does not reveal the internal protocol implementation, the wire format of the connector ID, or the schema of the options string.

## Callback contract

`ProxyConnectorSupportSet` extends the protected-network/service callback contract and exposes:

- `connectFinished(String, boolean, String)`
- `fdConnProtect(long): boolean`
- `logOutput(String)`
- `networkStatusChanged(long)`
- `shutdown(long)`

`ProxyServiceSupportSet` exposes the service-level subset. These callbacks define control and lifecycle signals; they do not by themselves prove end-to-end data-plane health.

## What remains unknown

- The producer and semantic schema of `connectorStartId`.
- The producer and schema of `connectorStartOptions`.
- Whether the connector identifier selects a server profile, a remotely provisioned connector, or another native-side object.
- How server credentials and protocol-specific parameters reach the Go runtime.
- Which native protocol engines are actually compiled into the SDK and which are enabled at runtime.
- Whether a local SOCKS listener is created by the proxy service or another component.

The presence of environment variables named XRAY and SINGBOX is not proof that either engine is the active connector for a given session.

## Nova Engine design implications

Nova must define its own explicit, versioned contract rather than mirror opaque strings:

- `ConnectionProfile`: protocol, endpoint, port, transport, TLS/security settings, authentication material reference, DNS policy, and routing policy.
- `EngineOptions`: validated runtime tuning options, independent of profile identity.
- `ConnectionRequest`: unique request ID plus profile ID and options.
- A strict state machine separating permission granted, TUN established, core initialized, connector started, protected sockets ready, handshake complete, and verified traffic.
- Socket protection must fail closed. A missing Android VPN service reference must never be treated as successful protection.
- A connection is not `CONNECTED` until real TCP and UDP/DNS traffic checks pass through the tunnel.

## Status

Phase 03: source-level Flutter request and native connector argument boundary mapped.

Not completed:
- Native profile schema discovery.
- Native protocol engine identification.
- Independent Nova Engine implementation.
- Android build.
- Throughput, latency, reconnect, battery, or real traffic tests.

Next phase: trace the producer of `connectorStartId` and `connectorStartOptions` through the app's connection-result/configuration callbacks and API-config-loader path. In parallel, establish a clean, independently licensed Nova engine stack and benchmark plan before choosing implementation dependencies.
