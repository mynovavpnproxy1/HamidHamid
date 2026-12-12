# Phase 01 — Android TUN to native TProxy data path

Date: 2026-11-24

## Scope and evidence

This phase traces the Android VPN interface setup and the handoff to the native tunnel in the inspected Jump source snapshot:

- Repository: https://github.com/mynovavpnproxy1/Jump
- Source revision: 953de72c84a6605844795b49233bd6b7cc35715c
- Primary file: `JumpJumpVPN_v3.5.2(352)_src (1)/smali/app/jumpjumpvpn/jumpjumpvpn/vpn/service/V2RayVpnService.smali`

This is static source inspection. It does not establish runtime performance, successful packet forwarding, or the license status of any bundled native component.

## Confirmed Android TUN setup

The service extends Android `VpnService`. Its VPN builder configures:

- Non-blocking TUN: `setBlocking(false)`
- MTU: 9000 (`0x2328`)
- Interface address: `198.18.0.1/32`
- IPv4 default route: `0.0.0.0/0`
- DNS server: `1.1.1.1`
- Session label: `XVPN`

It then calls `VpnService.Builder.establish()`, stores the resulting `ParcelFileDescriptor`, and invokes its tunnel-start method.

## Confirmed native handoff

The tunnel-start method creates a cache file named `tproxy.conf`. It reads the `socksPort` preference, with a default value of hexadecimal `0xd874` = decimal **55412**, and writes a configuration containing:

- connect timeout: 10000 ms
- TCP read/write timeout: 300000 ms
- UDP read/write timeout: 60000 ms
- tunnel MTU: 9000
- SOCKS5 listener address: `127.0.0.1`
- SOCKS5 listener port: preference `socksPort` (default 55412)
- UDP mode: `udp`

After writing the config, it obtains the TUN descriptor using `ParcelFileDescriptor.getFd()` and calls the native method:

`TProxyStartService(configFileAbsolutePath, tunFileDescriptor)`

This confirms the argument order: configuration-file path first, TUN file descriptor second. The native library is loaded as `hev-socks5-tunnel`; the class also declares `TProxyStopService()`.

## Data-path model supported by the source

The source supports this high-level architecture:

`Android apps -> Android VPN TUN -> hev-socks5-tunnel native TUN-to-SOCKS bridge -> 127.0.0.1:55412 SOCKS5 endpoint -> separately initialized proxy core/connector -> remote proxy server`

The local SOCKS5 endpoint is configured in the bridge config. The inspected Java/Smali file does not identify which proxy protocol/core serves that endpoint; that remains a separate investigation.

## Important interpretation and cautions

1. The class name `V2RayVpnService` is not proof that the embedded proxy core is V2Ray or Xray.
2. The 9000 MTU is a configured value, not evidence that 9000-byte packets work end-to-end on all networks. Nova Engine must use a validated MTU strategy and avoid fragmentation/black-hole issues.
3. The 55412 value is a default preference, not necessarily the runtime port in every session.
4. A successful `establish()` or native start call is not proof that user traffic reaches the internet. Nova must verify byte counters and real TCP/UDP requests through the tunnel.
5. This analysis is for architecture learning only. Do not copy Jump's native binaries, SDK, or proprietary implementation into Nova without explicit compatible licensing.

## Nova Engine design implications

The independent implementation should keep the following boundaries explicit:

- Android `VpnService`: permission, TUN builder, descriptor lifecycle, network changes, and socket protection.
- TUN engine: a maintained, license-compatible native TUN-to-proxy adapter or an independently implemented equivalent.
- Local proxy interface: loopback SOCKS5 (or another documented internal interface) with an ephemeral/controlled port and strict lifecycle management.
- Proxy core: independently selected, maintained, license-compatible implementation; protocol support must be established from its documentation and tests.
- Health/telemetry: distinguish VPN interface established, native bridge running, proxy core ready, handshake complete, and actual traffic flowing.

Do not copy the 9000 MTU blindly. Benchmark safe MTU values on Wi-Fi and mobile networks, and measure throughput, RTT, packet loss, CPU, battery, and reconnect time.

## Open questions for the next phase

- Inspect the native bridge's documented configuration semantics and compatible open-source licensing.
- Trace the SDK initialization and identify which component starts/listens on the local SOCKS port.
- Determine how proxy profiles are translated into the connector/core configuration.
- Inspect network callback behavior and how the service binds/protects outbound sockets.
- Select a clean, independently licensed Nova Engine stack before writing implementation code.

## Status

Phase 01 source trace: **completed for the Java/Smali TUN-to-native handoff**.

Not completed: native implementation internals, proxy-core identity, runtime traffic verification, performance benchmarking, Nova implementation, APK build.
