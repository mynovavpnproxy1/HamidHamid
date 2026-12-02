import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_v2ray_client/flutter_v2ray.dart';
import 'package:flutter_wireguard_tunnel/flutter_wireguard_tunnel.dart';
import 'package:http/http.dart' as http;

/// رابط اپ با دو موتور مستقل VPN:
/// - Xray برای VLESS، VMess، Shadowsocks و Trojan
/// - WireGuard برای پروفایل‌های استاندارد wg-quick
///
/// Android فقط یک VPN فعال را در هر لحظه می‌پذیرد؛ بنابراین هنگام تعویض
/// پروتکل، موتور قبلی پیش از راه‌اندازی موتور بعدی متوقف می‌شود.
class VpnService {
  VpnService._() : _engine = V2ray(onStatusChanged: _publishStatus);

  static final VpnService instance = VpnService._();

  factory VpnService() => instance;

  static final StreamController<V2RayStatus> _statuses =
      StreamController<V2RayStatus>.broadcast();

  static const WireGuardTunnel _wireGuard = WireGuardTunnel();
  static bool _wireGuardActive = false;
  static bool _wireGuardStateCheckInProgress = false;
  static Timer? _wireGuardMonitor;
  static int _wireGuardGeneration = 0;
  static _VpnEngine _activeEngine = _VpnEngine.none;
  static bool _initialized = false;
  static Future<void>? _initializing;
  static V2RayStatus _latestStatus = V2RayStatus();

  final V2ray _engine;
  bool _attemptInProgress = false;

  // سقف مدت هر نشست، برای هر دو موتور یکسان است.
  static const Duration _sessionLimit = Duration(hours: 2);

  static Timer? _sessionTimer;
  static bool _sessionStarted = false;
  static int _sessionGeneration = 0;

  static void _cancelSessionTimer() {
    _sessionGeneration++;
    _sessionTimer?.cancel();
    _sessionTimer = null;
    _sessionStarted = false;
  }

  static void _startSessionTimer() {
    if (_sessionStarted) return;

    _sessionStarted = true;
    final generation = ++_sessionGeneration;

    _sessionTimer = Timer(_sessionLimit, () {
      unawaited(_stopExpiredSession(generation));
    });
  }

  static Future<void> _stopExpiredSession(int generation) async {
    if (generation != _sessionGeneration || !_sessionStarted) return;

    try {
      if (_wireGuardActive) {
        await _wireGuard.stop();
        _wireGuardActive = false;
        _activeEngine = _VpnEngine.none;
        _stopWireGuardMonitor();
        _publishWireGuardStatus('DISCONNECTED');
      } else {
        await instance._engine.stopV2Ray();
        _activeEngine = _VpnEngine.none;
        _publishWireGuardStatus('DISCONNECTED');
      }
    } catch (_) {
      // در صورت شکست توقف، برای همین نشست دوباره تلاش می‌شود.
    }

    if (generation != _sessionGeneration || !_sessionStarted) return;

    if (_wireGuardActive || _latestStatus.state.toUpperCase() != 'DISCONNECTED') {
      _sessionTimer = Timer(const Duration(seconds: 5), () {
        unawaited(_stopExpiredSession(generation));
      });
    } else {
      _cancelSessionTimer();
    }
  }

  static void _publishStatus(V2RayStatus status) {
    // Ignore delayed Xray callbacks after another engine has taken ownership.
    if (_activeEngine != _VpnEngine.xray) return;
    _latestStatus = status;

    switch (status.state.toUpperCase()) {
      case 'CONNECTED':
        _startSessionTimer();
        break;
      case 'DISCONNECTED':
        _cancelSessionTimer();
        break;
    }

    if (!_statuses.isClosed) _statuses.add(status);
  }

  static void _publishWireGuardStatus(String state) {
    final status = V2RayStatus(
      state: state,
      duration: '00:00:00',
    );
    _latestStatus = status;
    if (state.toUpperCase() == 'CONNECTED') {
      _startSessionTimer();
    } else if (state.toUpperCase() == 'DISCONNECTED') {
      _cancelSessionTimer();
    }
    if (!_statuses.isClosed) _statuses.add(status);
  }

  Stream<V2RayStatus> get statusChanges => _statuses.stream;

  V2RayStatus get currentStatus => _latestStatus;

  /// تأخیر اختصاصی موتور Xray؛ برای WireGuard ممکن است مقدار معتبری نداشته باشد.
  Future<int> getConnectedServerDelay() => _engine.getConnectedServerDelay();

  Future<void> initialize() async {
    if (_initialized) return;

    final pending = _initializing;
    if (pending != null) {
      await pending;
      return;
    }

    final initialization = _engine.initialize(
      notificationIconResourceType: 'mipmap',
      notificationIconResourceName: 'ic_launcher',
    );
    _initializing = initialization;

    try {
      await initialization;
      _initialized = true;
    } finally {
      _initializing = null;
    }
  }

  Future<void> connect({
    required String profile,
    required String remark,
    Duration timeout = const Duration(seconds: 25),
  }) async {
    if (_attemptInProgress) throw const VpnConnectionBusyException();

    _attemptInProgress = true;

    try {
      final value = profile.trim();
      if (value.isEmpty) {
        throw const FormatException('VPN profile is empty.');
      }

      if (_isWireGuardProfile(value)) {
        await _connectWireGuard(value, timeout: timeout);
      } else {
        await _connectXray(value, remark: remark, timeout: timeout);
      }
    } finally {
      _attemptInProgress = false;
    }
  }

  bool _isWireGuardProfile(String profile) =>
      RegExp(r'^\[Interface\]\s*$', multiLine: true).hasMatch(profile);

  Future<void> _connectWireGuard(
    String profile, {
    required Duration timeout,
  }) async {
    // Stop whichever engine currently owns Android's single VPN slot.
    if (_wireGuardActive) {
      await _wireGuard.stop();
      _wireGuardActive = false;
      _activeEngine = _VpnEngine.none;
      _wireGuardGeneration++;
      _stopWireGuardMonitor();
      _cancelSessionTimer();
      _publishWireGuardStatus('DISCONNECTED');
    }
    await initialize();
    await _engine.stopV2Ray();
    _activeEngine = _VpnEngine.none;
    _cancelSessionTimer();

    final config = WireGuardConfig.parse(profile);
    final prepared = await _wireGuard.prepare();
    if (!prepared) throw const VpnPermissionException();

    final generation = ++_wireGuardGeneration;
    _activeEngine = _VpnEngine.wireGuard;
    _publishWireGuardStatus('CONNECTING');

    final startedAt = DateTime.now();
    final startFuture = _wireGuard.start(config);
    try {
      await startFuture.timeout(timeout);
      if (generation != _wireGuardGeneration) {
        throw const VpnConnectionException();
      }

      _wireGuardActive = true;
      final state = await _wireGuard.state().timeout(
        _remainingTimeout(startedAt, timeout),
      );
      if (state != WireGuardState.up) {
        throw const VpnConnectionException();
      }

      await _verifyWireGuardDataPlane(
        config,
        timeout: _remainingTimeout(startedAt, timeout),
      );
      if (generation != _wireGuardGeneration) {
        throw const VpnConnectionException();
      }

      _publishWireGuardStatus('CONNECTED');
      _startWireGuardMonitor(generation);
      _startSessionTimer();
    } on TimeoutException {
      // Future.timeout does not cancel the native start. If it completes late,
      // issue another stop so a late tunnel cannot remain untracked.
      _wireGuardGeneration++;
      unawaited(startFuture.then<void>(
        (_) => _cleanupWireGuardAfterFailedConnect(),
        onError: (Object _, StackTrace __) {},
      ));
      await _cleanupWireGuardAfterFailedConnect();
      throw const VpnConnectionTimeoutException();
    } catch (_) {
      _wireGuardGeneration++;
      await _cleanupWireGuardAfterFailedConnect();
      rethrow;
    }
  }

  Duration _remainingTimeout(DateTime startedAt, Duration timeout) {
    final remaining = timeout - DateTime.now().difference(startedAt);
    if (remaining <= Duration.zero) throw TimeoutException('VPN timeout');
    return remaining;
  }

  Future<void> _cleanupWireGuardAfterFailedConnect() async {
    try {
      await _wireGuard.stop();
      _wireGuardActive = false;
      _activeEngine = _VpnEngine.none;
      _stopWireGuardMonitor();
      _cancelSessionTimer();
      _publishWireGuardStatus('DISCONNECTED');
    } catch (_) {
      // Keep ownership and the two-hour watchdog if native shutdown failed.
      _wireGuardActive = true;
      _activeEngine = _VpnEngine.wireGuard;
      _startSessionTimer();
      _startWireGuardMonitor(_wireGuardGeneration);
    }
  }

  void _startWireGuardMonitor(int generation) {
    _stopWireGuardMonitor();
    _wireGuardMonitor = Timer.periodic(const Duration(seconds: 2), (_) async {
      if (_wireGuardStateCheckInProgress ||
          generation != _wireGuardGeneration ||
          !_wireGuardActive) {
        return;
      }
      _wireGuardStateCheckInProgress = true;
      try {
        final state = await _wireGuard.state();
        if (generation == _wireGuardGeneration &&
            _wireGuardActive &&
            state != WireGuardState.up) {
          _wireGuardActive = false;
          _activeEngine = _VpnEngine.none;
          _stopWireGuardMonitor();
          _cancelSessionTimer();
          _publishWireGuardStatus('DISCONNECTED');
        }
      } catch (_) {
        // A transient status-query error is not proof that the tunnel is down.
      } finally {
        _wireGuardStateCheckInProgress = false;
      }
    });
  }

  static void _stopWireGuardMonitor() {
    _wireGuardMonitor?.cancel();
    _wireGuardMonitor = null;
  }

  Future<void> _verifyWireGuardDataPlane(
    WireGuardConfig config, {
    required Duration timeout,
  }) async {
    // Only probe an address that AllowedIPs explicitly routes through WG.
    // The pinned IPv4 socket keeps DNS/CDN address selection from bypassing
    // the configured route after the route check.
    final addresses = await InternetAddress.lookup(
      'api.ipify.org',
      type: InternetAddressType.IPv4,
    ).timeout(timeout);
    InternetAddress? probeAddress;
    for (final address in addresses) {
      if (address.type == InternetAddressType.IPv4 &&
          config.allowedIps.any(
            (cidr) => _ipv4AddressInCidr(address.address, cidr),
          )) {
        probeAddress = address;
        break;
      }
    }
    final targetAddress = probeAddress;
    if (targetAddress == null) {
      throw const VpnDataPlaneException();
    }

    final client = HttpClient()
      ..connectionTimeout = timeout
      ..findProxy = (_) => 'DIRECT'
      ..connectionFactory = (uri, proxyHost, proxyPort) {
        if (proxyHost != null || proxyPort != null) {
          throw const VpnDataPlaneException();
        }
        return Socket.startConnect(targetAddress, uri.port);
      };

    try {
      final request = await client
          .getUrl(Uri.https('api.ipify.org', '/'))
          .timeout(timeout);
      request.headers.set(HttpHeaders.cacheControlHeader, 'no-store');
      final response = await request.close().timeout(timeout);
      final address = await utf8.decoder.bind(response).join().timeout(timeout);
      final octets = address.trim().split('.');
      final validIpv4 = octets.length == 4 &&
          octets.every((part) {
            final value = int.tryParse(part);
            return value != null && value >= 0 && value <= 255;
          });
      if (response.statusCode != 200 || !validIpv4) {
        throw const VpnDataPlaneException();
      }
    } on VpnDataPlaneException {
      rethrow;
    } catch (_) {
      throw const VpnDataPlaneException();
    } finally {
      client.close(force: true);
    }
  }

  static bool _ipv4AddressInCidr(String address, String cidr) {
    final parts = cidr.trim().split('/');
    if (parts.length != 2) return false;
    final prefix = int.tryParse(parts[1]);
    if (prefix == null || prefix < 0 || prefix > 32) return false;

    int? toInt(String value) {
      final octets = value.split('.');
      if (octets.length != 4) return null;
      var result = 0;
      for (final octet in octets) {
        final number = int.tryParse(octet);
        if (number == null || number < 0 || number > 255) return null;
        result = (result << 8) | number;
      }
      return result;
    }

    final ip = toInt(address);
    final network = toInt(parts[0]);
    if (ip == null || network == null) return false;
    final mask = prefix == 0 ? 0 : (0xffffffff << (32 - prefix)) & 0xffffffff;
    return (ip & mask) == (network & mask);
  }

  Future<void> _connectXray(
    String profile, {
    required String remark,
    required Duration timeout,
  }) async {
    // WireGuard و Xray نباید هم‌زمان VPN سیستم را در اختیار بگیرند.
    if (_wireGuardActive) {
      await _wireGuard.stop();
      _wireGuardActive = false;
      _activeEngine = _VpnEngine.none;
      _wireGuardGeneration++;
      _stopWireGuardMonitor();
      _cancelSessionTimer();
      _publishWireGuardStatus('DISCONNECTED');
    }

    await initialize();
    _activeEngine = _VpnEngine.xray;

    if (!await _engine.requestPermission()) {
      _activeEngine = _VpnEngine.none;
      throw const VpnPermissionException();
    }

    final config = _toEngineConfig(profile);
    final connected = Completer<void>();
    final connectedFuture = connected.future;

    connectedFuture.then<void>(
      (_) {},
      onError: (Object _, StackTrace __) {},
    );

    var sawConnecting = false;
    final subscription = statusChanges.listen((status) {
      final state = status.state.toUpperCase();

      if (state == 'CONNECTING') sawConnecting = true;

      if (state == 'CONNECTED' && !connected.isCompleted) {
        connected.complete();
      } else if ((state == 'ERROR' ||
              (state == 'DISCONNECTED' && sawConnecting)) &&
          !connected.isCompleted) {
        connected.completeError(const VpnConnectionException());
      }
    });

    try {
      await _engine.startV2Ray(
        remark: remark,
        config: config,
        blockedApps: null,
        bypassSubnets: null,
        proxyOnly: false,
        notificationDisconnectButtonName: 'DISCONNECT',
      );

      await connectedFuture.timeout(timeout);
      await _verifyDataPlane();
    } on TimeoutException {
      await _stopPreservingFailure();
      throw const VpnConnectionTimeoutException();
    } on VpnDataPlaneException {
      await _stopPreservingFailure();
      rethrow;
    } catch (_) {
      await _stopPreservingFailure();
      throw const VpnConnectionException();
    } finally {
      await subscription.cancel();
    }
  }

  /// بررسی عبور واقعی ترافیک از مسیر VPN با درخواست HTTPS.
  Future<void> _verifyDataPlane() async {
    for (var attempt = 0; attempt < 3; attempt++) {
      try {
        final response = await http
            .get(
              Uri.https('api.ipify.org', '/'),
              headers: const {'Cache-Control': 'no-store'},
            )
            .timeout(const Duration(seconds: 7));
        final address = response.body.trim();
        final octets = address.split('.');
        final validIpv4 = octets.length == 4 &&
            octets.every((part) {
              final value = int.tryParse(part);
              return value != null && value >= 0 && value <= 255;
            });
        if (response.statusCode == 200 && validIpv4) return;
      } catch (_) {
        // هنگام نصب routeهای VPN چند بار با فاصله کوتاه تلاش می‌کنیم.
      }
      if (attempt < 2) {
        await Future<void>.delayed(const Duration(seconds: 1));
      }
    }
    throw const VpnDataPlaneException();
  }

  String _toEngineConfig(String profile) {
    final value = profile.trim();

    if (value.isEmpty) {
      throw const FormatException('VPN profile is empty.');
    }

    if (value.contains('://')) {
      return V2ray.parseFromURL(value).getFullConfiguration();
    }

    final decoded = jsonDecode(value);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException(
        'VPN profile must be a JSON object or supported share link.',
      );
    }

    return value;
  }

  Future<void> _stopPreservingFailure() async {
    try {
      await _engine.stopV2Ray();
      _activeEngine = _VpnEngine.none;
      _cancelSessionTimer();
      _publishWireGuardStatus('DISCONNECTED');
    } catch (_) {
      // Preserve a watchdog when native shutdown fails; do not claim disconnect.
      _startSessionTimer();
    }
  }

  Future<void> verifyActiveDataPlane() => _verifyDataPlane();

  Future<void> disconnect() async {
    if (_wireGuardActive) {
      // Do not clear the active flag or watchdog until native stop succeeds.
      await _wireGuard.stop();
      _wireGuardActive = false;
      _activeEngine = _VpnEngine.none;
      _wireGuardGeneration++;
      _stopWireGuardMonitor();
      _cancelSessionTimer();
      _publishWireGuardStatus('DISCONNECTED');
      return;
    }

    await initialize();
    await _engine.stopV2Ray();
    _activeEngine = _VpnEngine.none;
    _cancelSessionTimer();
    _publishWireGuardStatus('DISCONNECTED');
  }
}

enum _VpnEngine { none, xray, wireGuard }

class VpnPermissionException implements Exception {
  const VpnPermissionException();
}

class VpnConnectionBusyException implements Exception {
  const VpnConnectionBusyException();
}

class VpnConnectionException implements Exception {
  const VpnConnectionException();
}

class VpnConnectionTimeoutException implements Exception {
  const VpnConnectionTimeoutException();
}

class VpnDataPlaneException implements Exception {
  const VpnDataPlaneException();
}
