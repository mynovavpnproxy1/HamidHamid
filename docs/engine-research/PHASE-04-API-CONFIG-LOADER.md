# Phase 04 — Native API config loader and remote configuration boundary

Date: 2026-11-24

## Scope

Continue tracing where the connector startup identifiers and configuration inputs originate. This phase maps the visible Java/Smali boundary for the native API-config loader and Firebase Remote Config callback. It does not inspect or copy private native implementation code.

Source repository: https://github.com/mynovavpnproxy1/Jump
Source revision: 953de72c84a6605844795b49233bd6b7cc35715c

Relevant files:
- `smali/app/jumpjumpvpn/jumpjumpvpn/xvpn_core/XvpnCorePlugin.smali`
- `smali/app/jumpjumpvpn/jumpjumpvpn/xvpn_core/XvpnCorePlugin$r2.smali`
- `smali/app/jumpjumpvpn/jumpjumpvpn/xvpn_core/XvpnCorePlugin$d.smali`
- `smali_classes5/xvpnmobilesdk/ApiConfigLoaderSupportSet.smali`
- `smali_classes5/xvpnmobilesdk/Xvpnmobilesdk.smali`

## Confirmed API config loader request

The Flutter method-channel handler recognizes `apiConfigLoaderStart`. Its coroutine extracts two required strings from the argument map:

- `startID`
- `optionsJson`

It then calls the native Go/JNI API:

`apiConfigLoaderStart(startID, ApiConfigLoaderSupportSet callback, optionsJson)`

The handler reports the method-channel call as successful after invoking the native function. This is only request acceptance, not proof that configuration was fetched or parsed successfully.

## Callback contract and result path

The native callback interface exposes:

- `loadFinished(String, boolean, String)`
- `loadFirebaseRemoteConfig(String, String, ApiConfigFirebaseRemoteConfigLoadCallback)`

The app's `loadFinished` implementation posts a main-thread runnable using the third string argument. That runnable forwards the string into the app's `APICONFIGLOADERRESULT` event channel. The Java boundary therefore forwards a native loader result string to the Flutter-facing event system; the first two callback arguments are not used by this Java implementation.

The callback contract confirms a separate configuration-loading lifecycle. It does not disclose the internal JSON schema, server selection algorithm, or how the native loader turns the loaded result into a connector profile.

## Firebase Remote Config bridge

The app implements `loadFirebaseRemoteConfig` by invoking Firebase Remote Config and reading the key:

`jj_xconfig_urls`

On success, it passes that string to the native callback's `onSuccess`. On failure, it calls `onError` with the exception text.

This establishes that at least one native configuration-loading path can request a Firebase Remote Config value containing configuration URL data. It does not establish that all server profiles or all connection attempts use this mechanism.

## Updated lifecycle model (source-level)

The visible boundary now supports the following separated stages:

1. Flutter requests API configuration loading with `startID` and `optionsJson`.
2. Native API-config loader may call back into the app for Firebase Remote Config data.
3. Native loader reports a result string through `loadFinished`.
4. The app forwards that result through the `APICONFIGLOADERRESULT` event channel.
5. Separately, the VPN connection request persists `connectorStartId`, `connectorStartOptions`, request ID, and SOCKS port.
6. The Android VPN manager configures global native settings and invokes `proxyConnectorStart(connectorStartId, callback, connectorStartOptions)`.

The source snapshot does not prove the exact data dependency between the API-config loader output and the later connector-start values. That relationship remains an explicit open question rather than an assumed direct pipeline.

## Nova Engine implications

Nova should avoid a hidden remote-config dependency for its core connection path. Its own architecture should separate:

- profile retrieval and validation;
- immutable, versioned connection profile data;
- engine-specific options;
- TUN and local transport setup;
- native engine lifecycle;
- observable, verified traffic state.

Remote configuration may distribute endpoint metadata or feature flags, but connection-critical profile material should have a documented schema, integrity checks, expiry behavior, and a safe offline/cache policy. Secrets must not be logged or exposed through event channels.

## Open questions

- Which component produces `startID`, `optionsJson`, `connectorStartId`, and `connectorStartOptions`.
- Whether `APICONFIGLOADERRESULT` contains a profile list, a selected profile, or a transformed native object.
- Whether the API-config loader and proxy connector share a native profile store.
- How the loader validates downloaded configuration and handles stale or malformed data.
- Which protocol engines are available and selected at runtime.

## Status

Phase 04: API-config loader request/callback boundary and Firebase Remote Config key mapped.

Not completed:
- Native config schema.
- End-to-end mapping from remote configuration to connector profile.
- Native protocol engine identification.
- Independent Nova Engine implementation or tests.

Next: trace the app-side producer of the loader and connector arguments if the remaining source exposes it; then stop treating the opaque native SDK as a design dependency and evaluate independent, licensed engine components for Nova.
