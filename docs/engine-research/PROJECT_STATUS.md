# NovaVPN / Nova Engine — Project Status

Last updated: 2026-12-14
Canonical tracking file: this document. Update it after every verified milestone; never mark work complete without evidence.

## Current objective
Build Nova's own Android VPN engine with real packet forwarding, low latency, high throughput, stable reconnects, and measurable performance. Do not treat a UI state, successful JNI invocation, or TUN creation as proof of working internet traffic.

## Current phase
**Phase 05 — Connector input trace (expanded, still partially complete).**

Confirmed on the Jump reference source at revision `953de72c84a6605844795b49233bd6b7cc35715c`:
- Android `VpnService` creates the TUN interface.
- TUN file descriptor is handed to the native `hev-socks5-tunnel` bridge.
- A local SOCKS5 endpoint is configured in the bridge path; default observed port was 55412, but runtime value may vary.
- A separate Go/JNI SDK exposes proxy-service and proxy-connector lifecycle APIs.
- Android `connect` method-channel map persists `connectReqID`, `socksPort`, `connectorStartOptions`, `connectorStartId`, `bypass`, `preferredIps`, `httpHeaders`, `globalTlsFingerprint`, `httpProxyUrl`, and `debug`; optional `bypassApps` is converted to a set and stored under `passApps`.
- VPN manager applies global CDN preferred IPs, HTTP headers, TLS fingerprint, and optional HTTP proxy URL through native SDK setters before calling `proxyConnectorStart(connectorStartId, callback, connectorStartOptions)`.
- Native SDK also exposes active/all proxy-node-channel queries, active-channel selection, and core-config retrieval. Relationship to connector startup is not yet established.
- API config loader accepts `startID/optionsJson`, starts asynchronously, and emits a separate `APICONFIGLOADERRESULT` event. Its output-to-connector dataflow is unproven.
- Socket-protection callback delegates to Android `VpnService.protect(int)`; Nova must fail closed if protection cannot be applied.

Not established:
- Dart/AOT producer of the `connect` payload.
- Meaning/schema of `connectorStartId` and `connectorStartOptions`.
- Exact server/profile model and selected-node validation path.
- Whether API config-loader results feed node channels or connector arguments.
- Native Go/JNI core internals and protocol implementations.
- Any real traffic or performance result.

## Verified milestones and commits
1. Research log created — `03b10cee7a5eb2b103a9ebb1438b0fd9e0740fdd`.
2. TUN/data-path map — `efa636b4800549a4878efa40b3917375b921717f`.
3. Proxy connector lifecycle — `6e415193d58227d40fc2f5b77a52261424536135`.
4. Profile-to-connector boundary — `6c3c8fc08a551013098fb887c1469694ebd97968`.
5. API config-loader boundary — `8bf1b05b55f8f1c49fde9abb0d0675e5da524966`.
6. Engine stack/license candidate survey — `01fe1ba23df6e4cd53ab51ae2c80e5f1e0e22cfd`.
7. Phase 05 connector input trace — `6813a37722be42530630d9bfba4f7f4930cacb1f`.
8. Phase 06 candidate assessment — `9d77cbbf8eeb38e99ff2b1baad11deb3b3f6b1f4`.

## Next actions — in order
1. Trace the Flutter AOT call-site clues and Android event handlers for `APICONFIGLOADERRESULT`, active node channel, and all node channels.
2. Determine whether the node-channel objects contain server/profile configuration or only identifiers/metadata.
3. Verify exact upstream/version/license provenance for the candidate `libv2ray.aar`; do not integrate it before clearance.
4. Complete the architecture decision for Nova and define the independent, versioned connection/profile schema.
5. Implement a minimal Nova TUN-to-proxy proof of concept using independently written code and vetted dependencies.
6. Verify TCP, DNS, UDP, IPv4/IPv6, reconnect, and failure handling with packet-level evidence.
7. Benchmark latency (median/p95), throughput, loss/jitter, CPU, memory, battery, and thermal behavior.
8. Integrate into the Android app, then build and test the APK only when the user authorizes an APK build.
9. Before release, revisit the deferred open-source versus closed-source decision and remind the user to decide. Do not make that decision during engine development.

## Repository privacy
- `mynovavpnproxy1/Jump` was verified as **private** on 2026-11-24.
- `mynovavpnproxy1/Hamid` was verified as **public** on 2026-11-24. The available GitHub connector can read/write files but does not expose a repository-visibility change action. Do not claim this repository is private until its GitHub Settings visibility change is completed and re-verified.
- User's requested target: keep project/source repositories private until the app is finished and ready for release.

## Deferred decision
Open-source versus closed-source distribution is deliberately postponed until the engine and app are complete and release preparation begins. At that point, remind the user and review dependency licenses before publishing.

## Non-negotiable evidence rules
- GitHub work: only report committed after a real commit SHA and fetch verification.
- APK: only report built after a successful build output.
- VPN: only report connected after real traffic passes through the tunnel.
- Preserve working versions; do not overwrite user assets without permission.
- Do not copy proprietary Jump code or binaries into Nova.

## Latest work — Phase 06 (2026-11-24)
- Reviewed the account-accessible `mynovavpnproxy1/flutter_v2ray_client` source as an Xray native-TUN candidate.
- Confirmed its Android flow: establish TUN → pass TUN FD to Xray `startLoop(config, tunFd)` → Xray built-in TUN inbound; this removes the separate tun2socks bridge in that implementation.
- Identified two important patterns Nova must not inherit: native protector returns true if its service callback is absent (fail-open), and manager marks CONNECTED after core startup without proving user traffic.
- The plugin repo's top-level LICENSE is MIT, but its bundled `libv2ray.aar` provenance and transitive native licenses remain unverified. It is not approved for redistribution/integration yet.
- Full evidence: [PHASE-06-XRAY-TUN-CANDIDATE.md](PHASE-06-XRAY-TUN-CANDIDATE.md).
- Commit: `9d77cbbf8eeb38e99ff2b1baad11deb3b3f6b1f4`.

## Updated next actions
1. Verify exact upstream/version/license provenance for `libv2ray.aar`.
2. Locate and inspect the active Nova Android app repository; do not change a candidate/plugin repository without confirming it is the intended codebase.
3. Build a minimal TUN test harness only after provenance and project integration path are clear.
4. Run real TCP, DNS, UDP, IPv6, reconnect, and external-IP tests.
5. Benchmark candidate engines on equal hardware/network/profile before selecting for speed or latency.

## Repository visibility recheck — 2026-11-24
- `mynovavpnproxy1/Jump`: private.
- `mynovavpnproxy1/Hamid`: public.
- `mynovavpnproxy1/flutter_v2ray_client`: public.
- `mynovavpnproxy1/HamidHamid`: private; explicitly do not modify this repository.
- The available GitHub connection exposes repository metadata and file operations, but no repository-visibility mutation operation. Therefore Hamid and flutter_v2ray_client have NOT been made private. Do not claim otherwise. Their visibility must be changed in GitHub repository Settings and then rechecked.

## Phase 05 update — 2026-11-25
- The Android `connect` handler's wider payload was confirmed: connector ID/options, request ID, SOCKS port, bypass settings, optional bypass-app set, preferred IPs, HTTP headers, TLS fingerprint, HTTP proxy URL, debug/log-related settings.
- The VPN manager applies global network/TLS/HTTP values through Go/JNI setters and then calls `proxyConnectorStart` with the opaque connector ID/options.
- Separate node-channel APIs expose active/all node channels and active-channel selection; native core config can also be queried. Their relationship to connector arguments is not proven.
- `apiConfigLoaderStart(startID, optionsJson)` is asynchronous; callback results are emitted through `APICONFIGLOADERRESULT`. No dataflow to connector options is proven.
- Detailed trace: [PHASE-05-CONNECTOR-INPUT-TRACE.md](PHASE-05-CONNECTOR-INPUT-TRACE.md).
- New inspected source files include `XvpnCorePlugin.smali`, `XvpnCorePlugin$r2.smali`, `vpn/service/i.smali`, `vpn/service/i$a.smali`, `vpn/service/i$c$b.smali`, `vpn/service/i$a$d.smali`, and the SDK callback/API declarations.
- Phase 05 remains partial; no Dart producer, connector-options schema, native core implementation, Nova engine code, APK, or traffic test has been produced.


## Phase 05 event bridge update — 2026-11-25
- The API config-loader callback interface is `loadFinished(String, boolean, String)`. Android posts the third string argument to the main thread, then forwards it through EventChannel as `{event: 10, content: <string>}` under `APICONFIGLOADERRESULT`. Android does not parse the string or visibly pass it to the connector start call.
- Event enum value 7 is `PROXYNODECHANNEL`; value 10 is `APICONFIGLOADERRESULT`. EventChannel emits a two-field map: integer `event` and string `content`.
- The VPN service calls native getters for active/all proxy node channels and logs the returned strings. Node switching reads a `nodeID` Intent extra and passes it to `proxyServiceSetActiveProxyNodeChannel(String)`.
- This confirms a node-ID selection interface and asynchronous config-loader event transport, but not the native JSON schema, the selected-node data model, or any relationship between node IDs and connector IDs/options.
- No new implementation/build/traffic test was performed.


## Phase 05 — node-selection handoff update (2026-11-25)
- Message type 5 delivers `mainNodeID` to the VPN service. The receiver stores it in static in-memory field `i.q`; the first-open path reads it and sets the active native proxy node channel if non-empty. No durable preference write for this value was identified in the inspected path.
- A separate activity message type 26 carries `nodeID`; the service consumes it and calls `proxyServiceSetActiveProxyNodeChannel(String)`.
- The original producer of message type 5 and the Flutter/Dart event consumers remain unknown. No mapping to `connectorStartId` or `connectorStartOptions` is established.
- No engine implementation, build, or traffic test was performed.

## Phase 05 — Flutter bridge findings (2026-11-25)
- `keepConnectTask(String)` is the Android method-channel entry that forwards the argument as `mainNodeID` in service message type 5. The VPN service stores it in static in-memory state and later passes it to the native active-node setter during first-open handling.
- Service broadcast keys 29 and 32 each forward a `node` String as EventChannel event 7 (`PROXYNODECHANNEL`). The schema of this string is still unknown.
- API config loader output is separately forwarded as event 10 (`APICONFIGLOADERRESULT`); no link to node-channel payload or connector options is proven.
- The Flutter/Dart caller is AOT-compiled and was not recovered as readable source in this inspection.
- No Nova engine implementation, APK build, or real-traffic test has been completed.

### Phase 07 — engine contract baseline (2026-11-25)
- Added `docs/PHASE-07-NOVA-ENGINE-CONTRACT.md` and verified the committed file.
- Contract covers profile/request schema, core adapter boundary, service lifecycle, fail-closed protection, DNS/IP routing, and traffic/leak test gates.
- Current status remains design/research; no native core selected, no engine code implemented, no APK built, and no real traffic test completed.
- Next: verify candidate core source/license and exact native artifact provenance before selecting an engine.

### Native Xray candidate audit and protector patch — 2026-11-25
- Added `docs/PHASE-08-XRAY-CANDIDATE-AUDIT.md` and verified the committed audit.
- Patched the owned `flutter_v2ray_client` fork so missing/invalid socket protector context and callback exceptions fail closed; added JUnit test source.
- Updated the active app's pinned Git dependency to the patched commit.
- CI execution after this patch is not yet verified. No APK build or real traffic test is claimed.
- Remaining blockers: native CONNECTED state is not data-plane verification, bypass-subnet API naming conflicts with include-route behavior and needs an explicit documented contract; this is not yet a confirmed routing defect, IPv6 is sinkholed, DNS fallback is hard-coded, and AAR redistribution provenance/license needs independent verification.

### Native Xray licensing gate — 2026-11-25
Upstream AndroidLibXrayLite declares LGPL-3.0 and the referenced Xray-core source declares MPL-2.0. The plugin's MIT license is not sufficient to determine redistribution terms for its bundled native AAR. Exact AAR provenance/build recipe and complete notices remain unverified; closed-source/ad-supported distribution is not approved pending legal review.

### Data-plane verification gate — 2026-11-25
- The active Flutter app remains pinned to the owned `flutter_v2ray_client` fork at `89fdab138073333eb0eaf03ac2e16dbde874be1c`; the package name matches the generated Gradle project path `:flutter_v2ray_client`.
- The Android CI workflow runs `flutter pub get` from `app/`, executes the native plugin unit-test task from `app/android/`, builds the debug APK, and uploads `app/build/app/outputs/flutter-apk/app-debug.apk`.
- App connection success now requires an HTTPS request to `api.ipify.org` to return a valid IPv4 address after the native core reports CONNECTED. It retries up to three times; failure stops the engine and is treated as a failed server attempt.
- The Home screen stays in Connecting/Verifying state until the service-level data-plane probe succeeds. Restored sessions after app recreation are also probed before showing Connected. The displayed ping is queried only after that gate.
- Commits: initial service verification `e4d7cd4bcc59ae3ddfb18671b36f14cc6bc1a9ae`; initial UI gate `7a8e626a55945740a30b0b751483b37b616e0043`; restored-session verification service `e1be94c9c16250ffdda4cd619ec9df17dfc2a5bb` and UI `824642bf0fc2a8f042b93af7a0d4d6e3d9c18c1f`.
- GitHub file fetches verified both modified Dart files and the dependency pin. The commit status endpoint currently returns no checks; no CI success, APK artifact, native JUnit pass, or physical-device traffic test has yet been observed.
- This HTTPS probe is a first IPv4 TCP/HTTPS data-plane gate only. It does not establish UDP, IPv6 tunneling, DNS leak resistance, kill-switch behavior, reconnect stability, or AAR redistribution clearance.


### CI workflow validation correction — 2026-11-25
- Audited the active app workflow in `mynovavpnproxy1/HamidHamid`: Android steps run with `app/` as the working directory; `flutter pub get` resolves the app's Git-pinned plugin; Android Gradle files are generated under `app/android`; and the Gradle module name `:flutter_v2ray_client` matches the plugin package name.
- Corrected formatting validation to be non-mutating and to cover both `lib` and the existing `test` directory. Flutter tests are conditionally skipped only when no Dart test files exist. Native plugin JUnit tests remain ordered before debug APK build and artifact upload.
- Workflow commits: `f43291b3305183dc31391020f2a16a275cf32d76` and final correction `a2758b8a6fc9602c2dd4097c1f450a96d33f5eff`.
- The available workflow-run lookup returns only pull-request-triggered runs, while combined commit status shows no checks. Push-run result is therefore unknown; no APK or test success is claimed.

### Vox partner API integration — 2026-11-25
- Implemented the first Vox integration in the active app repository `mynovavpnproxy1/HamidHamid`: server-side partner API client, protected fresh VLESS config delivery, public VLESS location metadata, and app-side server-picker/config retrieval.
- Each NOVA installation/device ID maps to one idempotent Vox trial user. This matches the current device-registration model; it is not yet a full customer-account/multi-device identity system.
- The Vox partner key is configured only as backend secret `VOX_API_KEY`; no key has been created or stored in GitHub. Hamid must create a key in the Vox dashboard and add it to the backend host's secret environment settings.
- Only VLESS + Reality is exposed in this phase because the active Android engine is Xray-based. WireGuard and AmneziaWG still require a separate compatible Android engine integration.
- Automated tests were added for backend Vox request handling and Flutter location/config retrieval. GitHub Actions run for the latest integration commits is pending; no successful CI, APK, live Vox API call, or real traffic test is claimed.
- The next gate is to add the Vox key to the host secret store, deploy the backend, confirm live locations and the first test account, then verify VLESS + Reality on a physical Android device before extending the protocol set.

### UI regression repair — 2026-11-25
- Restored the approved NOVA UI from the isolated `ui/jumpjump-reference` branch into the active app without replacing the current verified VPN service or its HTTPS data-plane gate.
- Restored the horizontal pill-style connect control, theme-aware NOVA logo assets (light/dark), server-selection/favorites UI, and the dedicated settings screen. Restored storage for theme, favorites, and recent servers.
- Settings entries retained: «عضو شدن»، «تونل برنامه‌های گوشی»، theme, language list, contact, FAQ, privacy, terms, and app version. Per-app VPN and the searchable language picker are now functional; the join/contact/FAQ/privacy/terms options remain marked coming soon because no backend or published policy exists yet.
- Fixed native status handling: repeated CONNECTED events no longer demote an already data-plane-verified session to Connecting; late CONNECTED/CONNECTING events also cannot overwrite a Disconnecting state. Restored sessions still require `verifyActiveDataPlane()`; ping refresh starts only after verification.
- Main app commits: `dd6b0b2d0a6125b56445a440750ce9bf767dbcf4` (UI + state repair) and `863d2afeba9ba2ef5d036b838cdcdc3259021f6d` (late disconnect-event guard).
- GitHub fetches verified the changed source files, both logo assets, and that the current `vpn_service.dart` data-plane implementation was preserved.
- CI runs `45601917958`/`45602001694` (NOVA VPN CI) and `45601917962`/`45602001498` (CodeQL) both failed before runner assignment: zero steps, blank runner name, and no logs. The latter pair corresponds to final app commit `863d2afeba9ba2ef5d036b838cdcdc3259021f6d`. This matches the previously observed account-level Actions execution block; it does not establish a source-code failure. No new APK artifact, successful CI, or physical-device test is claimed.
- Next gate: resolve GitHub Actions runner/billing eligibility, then run Flutter formatting/analyzer/tests and the Android debug build. After a build, install on a physical device and verify stable status, real traffic, DNS/IPv6 behavior, and disconnect/reconnect.

### App settings and disconnect repair — 2026-12-14
- Added a per-app VPN settings screen backed by the `installed_apps` plugin. Selected packages are persisted, and the complement of the selection is passed to the Xray engine as `blockedApps`; WireGuard profiles do not receive this list because the WireGuard plugin has no equivalent per-app API.
- Replaced the inline language dropdown with a searchable picker covering the full `appLanguages` catalog. Persian/English strings remain the only complete translations; other languages keep their native name, text direction, and an English fallback.
- Added an explicit disconnect-intent guard (`ConnectionSession`). Late native `CONNECTED` events can no longer move the UI back to Connected after a user disconnect, and `VpnService.disconnect()` now retries a dropped stop command and serializes concurrent disconnect calls.
- Removed dead code: unused recent-server storage, unused `AuthService` token/logout/close helpers, and unused `DeviceService.clear()`.
- Added tests for the language catalog, connection intent guard, per-app allowlist complement, and storage normalization. A temporary standalone Dart SDK was used for formatting and focused type checks; Flutter analysis/tests and the Android build remain CI gates.
