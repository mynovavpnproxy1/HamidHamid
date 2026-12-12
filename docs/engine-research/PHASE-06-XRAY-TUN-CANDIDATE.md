# Phase 06 — Existing Xray TUN implementation assessment

## Scope
Assess the account-accessible `mynovavpnproxy1/flutter_v2ray_client` repository as a possible technical starting point for Nova's Android VPN data path. This is a source review only; no code was copied, changed, built, or run.

Inspected repository revision: `main` at tree `138faaddc216ef2b2960a0acd265151f065234e3`.
Repository visibility observed on 2026-11-24: public.

## Confirmed architecture

The repository contains a Flutter plugin and Android implementation:
- Dart API: `lib/flutter_v2ray.dart`
- Android method-channel plugin: `FlutterV2rayPlugin.java`
- VPN service: `V2rayVPNService.java`
- Core manager: `V2rayCoreManager.java`
- Native core artifact: `android/libs/libv2ray.aar` (58,163,651 bytes in Git tree).

The README identifies the Android native core as Xray v26.9.9 (release note dated 2026-09-17).

The VPN path is different from the Jump architecture previously mapped:
1. Android `VpnService.Builder` establishes the TUN interface.
2. The service gets `ParcelFileDescriptor.getFd()`.
3. It injects/ensures an Xray `tun` inbound in the JSON configuration.
4. It calls `CoreController.startLoop(config, tunFd)`.
5. Xray's built-in TUN inbound consumes the VPN file descriptor directly. The README says this replaced tun2socks in the 3.5.0 Android path.

This design avoids the separate TUN-to-SOCKS bridge for the default VPN mode and is a potentially simpler Nova prototype path.

## Important implementation observations and risks

1. **Socket protection**
   - `V2rayVPNService.onProtect(int)` delegates to Android `VpnService.protect(int)`.
   - However, `V2rayCoreManager.setUpListener()` registers a native protector that returns `true` if its service listener is null. Nova must not copy this fail-open behavior. Nova should fail closed and surface a protection error.

2. **Connected state is not traffic proof**
   - `startCore()` sets the manager state to CONNECTED after `startLoop(config, tunFd)` returns.
   - This is a process/core-start signal, not proof that remote packets pass. Nova must keep CONNECTING until independent TCP, DNS, UDP, and external-IP checks succeed.

3. **TUN routing**
   - The service uses MTU 1500, configures IPv4 default routing, attempts an IPv6 sinkhole route, and excludes the app itself from the VPN.
   - The code's bypass-subnet branch adds only the listed routes when bypass subnets are supplied; this behavior requires review before reuse.
   - DNS addresses are extracted from config where possible, otherwise fallback resolvers are added. DNS behavior requires real-device testing.

4. **Configuration assumptions**
   - `Utilities.parseV2rayJsonFile()` expects an `inbounds` array and extracts server address/port using specific outbound shapes (`vnext` or `servers`). Nova needs a robust parser/normalizer for supported protocols rather than relying on one assumed layout.
   - `ensureTunInbound()` modifies JSON to inject a TUN inbound, MTU, sniffing and DNS defaults. This needs compatibility tests against each supported Xray configuration type.

5. **Licensing/provenance gate**
   - The Flutter plugin repository has an MIT LICENSE.
   - Its `ATTRIBUTION.md` separately lists AndroidLibXrayLite, badvpn and flutter_v2ray, and directs readers to upstream licenses.
   - The bundled `libv2ray.aar` is a large native artifact. The plugin's MIT license alone does not establish the license/provenance of every embedded native component. Do not redistribute or integrate the AAR into Nova until its exact upstream version, license notices, and redistribution terms are verified.

## Assessment
This is the strongest concrete Android TUN/Xray implementation found in the accessible account repositories so far. It is a candidate for a controlled Nova prototype, not yet an approved dependency and not proven faster or more stable than other options. The direct Xray TUN path may reduce one forwarding layer compared with TUN-to-SOCKS, but performance must be measured on the same device, network, profile, and test endpoints.

## Next actions
1. Identify the exact source and version of the bundled `libv2ray.aar`, and verify all embedded licenses/notices.
2. Confirm whether this repository is intended to be the active Nova app engine source or merely a separate plugin project. Do not mutate it without explicit project-path confirmation.
3. Obtain/access the actual Nova Android app repository, then map its current VPN service, config parser, and plugin integration points.
4. If provenance is cleared, build a minimal test harness around native TUN and run TCP/DNS/UDP/IPv6 tests before any production integration.
5. Benchmark against alternative stacks; do not claim a speed advantage without measurements.

## Evidence files reviewed
- `README.md`
- `LICENSE`
- `ATTRIBUTION.md`
- `pubspec.yaml`
- `lib/flutter_v2ray.dart`
- `android/src/main/java/dev/amirzr/flutter_v2ray_client/FlutterV2rayPlugin.java`
- `android/src/main/java/dev/amirzr/flutter_v2ray_client/v2ray/core/V2rayCoreManager.java`
- `android/src/main/java/dev/amirzr/flutter_v2ray_client/v2ray/services/V2rayVPNService.java`
- `android/src/main/java/dev/amirzr/flutter_v2ray_client/v2ray/utils/Utilities.java`

## Status
Phase 06: source-level Xray native TUN candidate identified and reviewed. No dependency approved, no code copied, no build performed, and no real packet-forwarding test performed.
