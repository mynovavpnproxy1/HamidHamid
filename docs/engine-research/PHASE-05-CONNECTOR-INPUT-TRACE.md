# Phase 05 — Connector input and lifecycle trace

## Scope
Trace the Android/Flutter boundary that supplies the proxy connector's start arguments, follow their persistence into the VPN service manager, and identify what is still unknown about the actual server/profile configuration.

Reference source: `mynovavpnproxy1/Jump`
Inspected revision: `953de72c84a6605844795b49233bd6b7cc35715c`

## Confirmed source observations

### 1. Flutter method-channel payload is persisted by the Android plugin
File:
`JumpJumpVPN_v3.5.2(352)_src (1)/smali/app/jumpjumpvpn/jumpjumpvpn/xvpn_core/XvpnCorePlugin.smali`

The plugin's `connect` handler reads these map keys and writes them to SharedPreferences:
- `connectReqID` → integer
- `socksPort` → integer
- `connectorStartOptions` → string
- `connectorStartId` → string

The source explicitly obtains each value from the incoming method-channel map. This establishes the handoff contract at the Android plugin boundary. It does not reveal who originally constructs the values in Dart/Flutter.

### 2. VPN service manager reads the stored values
File:
`JumpJumpVPN_v3.5.2(352)_src (1)/smali/app/jumpjumpvpn/jumpjumpvpn/vpn/service/i.smali`

The manager reads `connectorStartOptions`, `connectorStartId`, and `connectReqID` from SharedPreferences. The values are then used during connector startup.

### 3. Native connector call
The manager constructs a `ProxyConnectorSupportSet` callback and calls:

```java
Xvpnmobilesdk.proxyConnectorStart(
    connectorStartId,
    callback,
    connectorStartOptions
);
```

The SDK declaration is in:
`JumpJumpVPN_v3.5.2(352)_src (1)/smali_classes5/xvpnmobilesdk/Xvpnmobilesdk.smali`

The callback interface declares:
- `connectFinished(String, boolean, String)`
- `fdConnProtect(long)`
- `logOutput(String)`
- `networkStatusChanged(long)`
- `shutdown(long)`

The log string `proxyConnectorStart success` occurs after the JNI call. It is not proof that the remote proxy is reachable or that user packets are forwarded.

### 4. Separate API config-loader input
File:
`JumpJumpVPN_v3.5.2(352)_src (1)/smali/app/jumpjumpvpn/jumpjumpvpn/xvpn_core/XvpnCorePlugin$r2.smali`

The API config loader method receives `startID` and `optionsJson`, then forwards them into the API-config-loader lifecycle. This is a separate method-channel operation. No direct equality or dependency between its arguments and `connectorStartId` / `connectorStartOptions` has been proven.

## Additional trace — 2026-11-25

### 5. Expanded `connect` method-channel payload
A fresh read of `XvpnCorePlugin.smali` at the same inspected revision confirmed the method name is literally `connect`. Its incoming map contains more than the four previously documented fields.

Confirmed fields and handling:
- `connectReqID`: required integer; copied to the plugin field and persisted.
- `socksPort`: required integer; persisted.
- `connectorStartOptions`: required string; persisted unchanged.
- `connectorStartId`: required string; persisted unchanged.
- `bypass`: required boolean; persisted.
- `bypassApps`: optional list converted to a set and stored in preferences under the key `passApps`.
- `preferredIps`: string; persisted.
- `httpHeaders`: string; persisted.
- `globalTlsFingerprint`: string; persisted.
- `httpProxyUrl`: string; persisted.
- `debug`: boolean; persisted.
- The same handler also prepares/persists log and file-related settings; the complete Dart-side construction remains unavailable.

This establishes that connector options are only one part of a larger connection request. It does **not** establish the schema or meaning of the opaque `connectorStartOptions` string.

### 6. Runtime consumption and global SDK settings
In `vpn/service/i.smali`, the VPN manager:
1. Reads `connectorStartOptions` and `connectorStartId` from the `xvpn_core` preferences.
2. Reads `connectReqID` and copies it into the manager's static request-ID field.
3. Reads `preferredIps`, `httpHeaders`, `globalTlsFingerprint`, and `httpProxyUrl`.
4. Passes the first three relevant global values to native SDK setters:
   - `setGlobalCdnPreferredIps(preferredIps)`
   - `setGlobalHttpHeaders(httpHeaders)`
   - `setGlobalTlsFingerprint(globalTlsFingerprint)`
   - `setGlobalHttpProxyUrl(httpProxyUrl)` when non-empty.
5. Calls `proxyConnectorStart(connectorStartId, callback, connectorStartOptions)`.

The manager checks that the required connector strings and HTTP-header value are non-empty before proceeding through the observed startup path. The native SDK receives the connector options as an opaque string; the Java/Smali layer does not parse it.

### 7. Node-channel APIs are a separate observable surface
The native SDK also declares:
- `proxyServiceGetActiveProxyNodeChannel()`
- `proxyServiceGetProxyNodeChannels()`
- `proxyServiceGetCoreConfig()`
- `proxyServiceSetActiveProxyNodeChannel(String)`

The VPN service event handler queries the active node channel and all node channels and returns those values to the app layer. Separate callbacks set the active node channel. These methods show that the native proxy service exposes a node/channel model and a core-config query surface.

However, the inspected evidence does not prove how this proxy-service node/channel model relates to the `proxyConnectorStart` arguments, nor does the method declaration reveal the returned JSON schema or native protocol implementation.

### 8. API config-loader callback boundary
The `apiConfigLoaderStart` method-channel operation reads exactly `startID` and `optionsJson`, then invokes:
`Xvpnmobilesdk.apiConfigLoaderStart(startID, callback, optionsJson)`.

The method-channel call returns success immediately after the native start invocation. The callback later publishes a string result through the `APICONFIGLOADERRESULT` event. This confirms an asynchronous result channel, but no proven code path currently links that result to the connector's `connectorStartId` or `connectorStartOptions`.

## What this phase establishes
The confirmed path is now more detailed:

Flutter method-channel `connect` map
→ Android plugin validates/casts and persists connector + routing/global settings
→ VPN service manager reads the persisted values
→ global network/TLS/HTTP settings are applied to the Go/JNI SDK
→ Go/JNI receives connector ID, callback, and opaque connector-options string.

A separate API-config-loader operation accepts `startID/optionsJson` and reports results asynchronously through `APICONFIGLOADERRESULT`. The native proxy service separately exposes active/all node-channel queries and core-config retrieval.

## Still unresolved
1. Which Dart/Flutter code creates the `connect` map and its connector values.
2. Whether `connectorStartId` is a server ID, connector implementation ID, lookup key, or another identifier.
3. The exact schema and semantics of `connectorStartOptions`.
4. How the selected server/profile is retrieved, validated, and represented.
5. Whether API config-loader output feeds the selected-node/profile data or connector arguments.
6. How proxy-service node channels map to connector instances.
7. The schema returned by native core-config/node-channel methods.
8. The protocol engines and native implementation behind the Go/JNI boundary.

The decompiled Jump repository contains Flutter AOT assets rather than editable Dart source; the original producer cannot be read as ordinary Dart from the current source snapshot. Native Go/JNI method declarations expose API names but not the internal implementation.

## Next investigation
1. Search the Flutter AOT binary and asset metadata for method-channel names, connector key strings, profile/node terminology, and API-config event identifiers. Treat string presence as a lead only; it does not recover control flow or prove the producer.
2. Trace the Android event bridge that receives `APICONFIGLOADERRESULT` and node-channel responses, then inspect any model/parser applied to those returned strings.
3. Inspect the native library's exported symbols/metadata only to map provenance and interfaces; do not copy proprietary binaries or claim protocol support from symbol names alone.
4. Keep the Phase 05 conclusion partial unless a real producer or native schema is recovered.

## Nova Engine implications
Nova must define its own explicit, versioned connection request and profile schema. Keep the selected profile identity, connector implementation ID, connector configuration, TUN descriptor, and local proxy endpoint as distinct typed fields. Validate all inputs before startup. Apply HTTP/TLS/DNS overrides only when explicitly present and validated. Socket protection must fail closed. The UI must not report CONNECTED until independent TCP and DNS/UDP traffic checks pass.

## Evidence files
- `XvpnCorePlugin.smali` — method-channel `connect` payload and `apiConfigLoaderStart` dispatch.
- `XvpnCorePlugin$r2.smali` — `startID/optionsJson` forwarding and asynchronous start acknowledgment.
- `vpn/service/i.smali` — preference reads, global SDK settings, and `proxyConnectorStart`.
- `vpn/service/i$a.smali` — active/all node-channel query events.
- `vpn/service/i$c$b.smali` and `vpn/service/i$a$d.smali` — active node-channel setter call sites.
- `xvpnmobilesdk/Xvpnmobilesdk.smali` — native Go/JNI API declarations.
- `xvpnmobilesdk/ProxyConnectorSupportSet.smali` — connector callback contract.
- `xvpnmobilesdk/ProxyServiceSupportSet.smali` — proxy-service callback contract.

## Status
Phase 05: expanded Android method-channel payload, runtime settings, and node-channel API surfaces confirmed. Dart/AOT producer, connector-options schema, config-loader dataflow, and native core internals remain unresolved.
No Jump binaries or proprietary SDK code were copied into Nova. No Nova engine implementation, APK build, or real traffic test was performed.


## Additional event/result trace — 2026-11-25

### 9. API config-loader completion callback is now traced to Flutter event delivery
The SDK callback interface `ApiConfigLoaderSupportSet` declares:
- `loadFinished(String, boolean, String)`
- `loadFirebaseRemoteConfig(String, String, ApiConfigFirebaseRemoteConfigLoadCallback)`

The Android `XvpnCorePlugin.loadFinished(...)` implementation posts a Runnable to the main Looper, passing the third string argument. That Runnable calls the static `XvpnCorePlugin.m(String)` method. The method checks the string is non-null and publishes it to the event sink as event `APICONFIGLOADERRESULT`.

The event bridge `xvpn_core/o.smali` packages every event as a map with:
- `event`: integer enum value (for `APICONFIGLOADERRESULT`, value 10)
- `content`: the original string

It then calls Flutter's EventChannel sink `success(map)`. Thus the native API-config-loader result is forwarded as an opaque string to Flutter. The inspected Android callback does not parse it or pass it to `proxyConnectorStart`.

Important limitation: the callback signature has three parameters, but this Java-side implementation forwards only the third string parameter. The semantics of the first two callback parameters and the payload schema remain unknown without native implementation/Dart consumer evidence.

### 10. Proxy node-channel query and selection boundary
The SDK declares:
- `proxyServiceGetActiveProxyNodeChannel(): String`
- `proxyServiceGetProxyNodeChannels(): String`
- `proxyServiceGetCoreConfig(): String`
- `proxyServiceSetActiveProxyNodeChannel(String)`

Android's VPN-service BroadcastReceiver handles a query-active-node-channel message by calling the native getter and logging the returned string. The all-node-channels branch similarly calls `proxyServiceGetProxyNodeChannels()`. Separate receiver/coroutine handlers read the Intent extra `nodeID` and pass it to `proxyServiceSetActiveProxyNodeChannel(nodeID)`; a first-open/timer path also sets the active node using a stored node ID.

This establishes that node selection uses a string node identifier and that native service methods return strings for active/all node-channel state. It still does not reveal the JSON schema, whether the returned strings contain full connection configs or only metadata, or how this proxy-service node model relates to the separate `proxyConnectorStart` API.

### 11. Event enum and bridge shape
The Android event enum `xvpn_core/d.smali` includes `PROXYNODECHANNEL` (integer 7) and `APICONFIGLOADERRESULT` (integer 10). The EventChannel bridge `xvpn_core/o.smali` emits `{event: <enum integer>, content: <string>}` to Flutter. This is a transport envelope only; it does not describe the content string's internal schema.

## Revised next investigation
1. Inspect the Flutter AOT/Dart consumer for event IDs 7 and 10 and for the `connect` method-channel map; string matches are leads, not proof of data flow.
2. Inspect all-node/active-node returned content only if a runtime sample or an independently documented schema becomes available. The decompiled Java wrapper alone cannot reveal native return values.
3. Trace the selected `nodeID` persistence source and compare it with connector ID/options, without assuming they are equivalent.
4. Continue treating the connector-options string and native core implementation as opaque until direct evidence is recovered.


### 12. Selected-node handoff and in-memory source (2026-11-25)
The Android service receiver handles message type 5 by reading the Intent string extra `mainNodeID`. If non-null, it calls the synthetic setter `i.A(String)`, then invokes `r0()`. The getter `i.f()` returns the same static field `i.q`; the first-open coroutine reads that value and passes it to `proxyServiceSetActiveProxyNodeChannel(String)` when non-empty. This establishes an in-memory handoff for the main/keep-connected node ID, not durable persistence: no SharedPreferences write for `mainNodeID` was found in the inspected path.

A separate activity-to-service message path is visible in `XvpnCorePlugin$b2.smali`: it sends message type 26 with map key `nodeID` to the service action. The service-side switch-node coroutine reads Intent extra `nodeID` and calls `proxyServiceSetActiveProxyNodeChannel(String)`. The broadcast helper uses action `app.jumpjumpvpn.jumpjumpvpn.vpn.action.service`; the activity-side helper uses `app.jumpjumpvpn.jumpjumpvpn.vpn.action.activity`.

The source that initially chooses/provides `mainNodeID` and the Dart/AOT consumer remain unresolved. This does not establish any mapping to `connectorStartId` or `connectorStartOptions`.

Evidence: `vpn/service/i$a.smali` (message type 5, lines 352-383); `vpn/service/i.smali` (`f()` returns static `q`, and `A(String)` sets it); `vpn/service/i$a$d.smali` (first-open native setter); `vpn/service/i$a$b.smali` (switch-node setter); `xvpn_core/XvpnCorePlugin$b2.smali` (type-26 sender); `vpn/util/e.smali` (broadcast action names).

Next: trace the caller that constructs message type 5 and supplies `mainNodeID`, then inspect the Flutter AOT string/method-channel clues for event IDs 7/10 and `connect`.

### 13. Keep-connect producer and node-channel event bridge (2026-11-25)
The previously unresolved Android-side producer of `mainNodeID` is now identified: method-channel method `keepConnectTask` is handled in `XvpnCorePlugin.d(...)`. Its coroutine `XvpnCorePlugin$x0` obtains the call argument as a String, places it in map key `mainNodeID`, and sends service message type 5 through `vpn/util/e.b(...)`. The VPN service receiver reads that extra, stores it in static in-memory field `i.q`, then invokes `r0()`; the first-open path reads `i.q` and calls `proxyServiceSetActiveProxyNodeChannel(String)` if non-empty. This closes the Android plugin handoff, but the Dart/AOT caller that supplies the String remains unavailable in readable source.

The activity-side receiver also consumes service broadcast message keys 29 and 32. Both read the String extra `node`; when non-null they emit EventChannel event `PROXYNODECHANNEL` (enum value 7) with the raw string. This confirms two native-to-Flutter node-channel update paths, but does not disclose the payload schema or whether the strings are full configs versus node metadata. `APICONFIGLOADERRESULT` remains a separate event (enum value 10); no proven dataflow joins it to `PROXYNODECHANNEL` or `connectorStartOptions`.

Evidence: `xvpn_core/XvpnCorePlugin.smali` method dispatcher (`keepConnectTask`); `XvpnCorePlugin$x0.smali` (String argument -> `mainNodeID` -> message type 5); `vpn/service/i$a.smali` (type-5 consumer); `XvpnCorePlugin$mMsgReceiver$1.smali` (keys 29/32 -> event 7); `xvpn_core/d.smali` (event numeric values); `xvpn_core/o.smali` (event/content envelope).

Remaining unknowns: Flutter AOT caller and data model; payload schema for `node`; API-config result schema and any app-side transformation; relation, if any, between selected node IDs and connector start options.