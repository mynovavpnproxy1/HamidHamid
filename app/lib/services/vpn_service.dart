import 'dart:async';
import 'dart:convert';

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
        _publishWireGuardStatus('DISCONNECTED');
      } else {
        await instance._engine.stopV2Ray();
      }
    } catch (_) {
      // در صورت شکست توقف، برای همین نشست دوباره تلاش می‌شود.
    }

    if (generation != _sessionGeneration || !_sessionStarted) return;

    if (_wireGuardActive ||
        _latestStatus.state.toUpperCase() != 'DISCONNECTED') {
      _sessionTimer = Timer(const Duration(seconds: 5), () {
        unawaited(_stopExpiredSession(generation));
      });
    } else {
      _cancelSessionTimer();
    }
  }

  static void _publishStatus(V2RayStatus status) {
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
    _publishStatus(status);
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
    _cancelSessionTimer();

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
      profile.toLowerCase().contains('[interface]');

  Future<void> _connectWireGuard(
    String profile, {
    required Duration timeout,
  }) async {
    // وضعیت واقعی تونل را هم بررسی می‌کنیم؛ مقدار حافظه‌ای ممکن است
    // پس از بازیابی نشست با وضعیت سرویس اندروید یکسان نباشد.
    await _stopWireGuardIfRunning();

    // پیش از شروع WireGuard، موتور Xray را متوقف می‌کنیم.
    await initialize();
    await _engine.stopV2Ray();

    final config = WireGuardConfig.parse(profile);
    final prepared = await _wireGuard.prepare();
    if (!prepared) throw const VpnPermissionException();

    _publishWireGuardStatus('CONNECTING');

    try {
      await _wireGuard.start(config).timeout(timeout);
      _wireGuardActive = true;

      final state = await _wireGuard.state();
      if (state != WireGuardState.up) {
        throw const VpnConnectionException();
      }

      _publishWireGuardStatus('CONNECTED');
      await _verifyDataPlane();
    } catch (_) {
      try {
        await _wireGuard.stop();
      } catch (_) {
        // خطای توقف جای خطای اصلی را نمی‌گیرد.
      }
      _wireGuardActive = false;
      _publishWireGuardStatus('DISCONNECTED');
      rethrow;
    }
  }

  Future<void> _stopWireGuardIfRunning() async {
    final state = await _wireGuard.state();
    if (state == WireGuardState.up) {
      await _wireGuard.stop();
      await _waitForWireGuardDown();
    }
    if (_wireGuardActive || state == WireGuardState.up) {
      _wireGuardActive = false;
      _publishWireGuardStatus('DISCONNECTED');
    }
  }

  Future<void> _connectXray(
    String profile, {
    required String remark,
    required Duration timeout,
  }) async {
    // WireGuard و Xray نباید هم‌زمان VPN سیستم را در اختیار بگیرند.
    // وضعیت واقعی موتور را می‌خوانیم تا پس از بازیابی اپ نیز تونل قبلی
    // قبل از راه‌اندازی Xray متوقف شود.
    await _stopWireGuardIfRunning();

    await initialize();

    if (!await _engine.requestPermission()) {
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
        final response = await http.get(
          Uri.https('api.ipify.org', '/'),
          headers: const {'Cache-Control': 'no-store'},
        ).timeout(const Duration(seconds: 7));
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
    } catch (_) {
      // خطای توقف نباید جای خطای اصلی اتصال را بگیرد.
    }
  }

  Future<void> verifyActiveDataPlane() => _verifyDataPlane();

  Future<void> _waitForWireGuardDown({
    Duration timeout = const Duration(seconds: 8),
  }) async {
    final deadline = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(deadline)) {
      if (await _wireGuard.state() == WireGuardState.down) return;
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    throw TimeoutException('WireGuard tunnel did not stop in time.');
  }

  Future<void> disconnect() async {
    _cancelSessionTimer();
    await initialize();

    // وضعیت واقعی WireGuard را می‌خوانیم؛ متغیر حافظه‌ای ممکن است پس از
    // بازگشت اپ یا بازیابی نشست با وضعیت سرویس اندروید همگام نباشد.
    final wireGuardState = await _wireGuard.state();
    if (_wireGuardActive || wireGuardState == WireGuardState.up) {
      if (wireGuardState == WireGuardState.up) {
        await _wireGuard.stop();
      }
      // stop() فرمان را اجرا می‌کند؛ پیش از اعلام قطع، پایین‌آمدن تونل را
      // از خود موتور تأیید می‌کنیم.
      await _waitForWireGuardDown();
      _wireGuardActive = false;
      _publishWireGuardStatus('DISCONNECTED');
      return;
    }

    // Xray نیز فقط پس از callback واقعی DISCONNECTED قطع‌شده اعلام می‌شود.
    final disconnected = Completer<void>();
    final subscription = statusChanges.listen((status) {
      if (status.state.toUpperCase() == 'DISCONNECTED' &&
          !disconnected.isCompleted) {
        disconnected.complete();
      }
    });

    try {
      await _engine.stopV2Ray();
      if (_latestStatus.state.toUpperCase() != 'DISCONNECTED') {
        try {
          await disconnected.future.timeout(const Duration(seconds: 4));
        } on TimeoutException {
          if (_latestStatus.state.toUpperCase() != 'DISCONNECTED') {
            // یک بار تلاش خودکار؛ کاربر نباید برای تکمیل قطع، دوباره بزند.
            await _engine.stopV2Ray();
            await disconnected.future.timeout(const Duration(seconds: 4));
          }
        }
      }
    } finally {
      await subscription.cancel();
    }
  }
}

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
, multiLine: true)
          .hasMatch(profile);

  Future<void> _connectWireGuard(
    String profile, {
    required Duration timeout,
  }) async {
    // اگر قبلاً Xray فعال بوده، ابتدا همان موتور را متوقف می‌کنیم.
    await initialize();
    await _engine.stopV2Ray();

    final config = WireGuardConfig.parse(profile);
    final prepared = await _wireGuard.prepare();
    if (!prepared) throw const VpnPermissionException();

    _publishWireGuardStatus('CONNECTING');

    try {
      await _wireGuard.start(config).timeout(timeout);
      _wireGuardActive = true;

      final state = await _wireGuard.state();
      if (state != WireGuardState.up) {
        throw const VpnConnectionException();
      }

      _publishWireGuardStatus('CONNECTED');
      await _verifyDataPlane();
    } catch (_) {
      try {
        await _wireGuard.stop();
      } catch (_) {
        // خطای توقف جای خطای اصلی را نمی‌گیرد.
      }
      _wireGuardActive = false;
      _publishWireGuardStatus('DISCONNECTED');
      rethrow;
    }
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
      _publishWireGuardStatus('DISCONNECTED');
    }

    await initialize();

    if (!await _engine.requestPermission()) {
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
        final response = await http.get(
          Uri.https('api.ipify.org', '/'),
          headers: const {'Cache-Control': 'no-store'},
        ).timeout(const Duration(seconds: 7));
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
    } catch (_) {
      // خطای توقف نباید جای خطای اصلی اتصال را بگیرد.
    }
  }

  Future<void> verifyActiveDataPlane() => _verifyDataPlane();

  Future<void> _waitForWireGuardDown({
    Duration timeout = const Duration(seconds: 8),
  }) async {
    final deadline = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(deadline)) {
      if (await _wireGuard.state() == WireGuardState.down) return;
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    throw TimeoutException('WireGuard tunnel did not stop in time.');
  }

  Future<void> disconnect() async {
    _cancelSessionTimer();
    await initialize();

    // وضعیت واقعی WireGuard را می‌خوانیم؛ متغیر حافظه‌ای ممکن است پس از
    // بازگشت اپ یا بازیابی نشست با وضعیت سرویس اندروید همگام نباشد.
    final wireGuardState = await _wireGuard.state();
    if (_wireGuardActive || wireGuardState == WireGuardState.up) {
      if (wireGuardState == WireGuardState.up) {
        await _wireGuard.stop();
      }
      // stop() فرمان را اجرا می‌کند؛ پیش از اعلام قطع، پایین‌آمدن تونل را
      // از خود موتور تأیید می‌کنیم.
      await _waitForWireGuardDown();
      _wireGuardActive = false;
      _publishWireGuardStatus('DISCONNECTED');
      return;
    }

    // Xray نیز فقط پس از callback واقعی DISCONNECTED قطع‌شده اعلام می‌شود.
    final disconnected = Completer<void>();
    final subscription = statusChanges.listen((status) {
      if (status.state.toUpperCase() == 'DISCONNECTED' &&
          !disconnected.isCompleted) {
        disconnected.complete();
      }
    });

    try {
      await _engine.stopV2Ray();
      if (_latestStatus.state.toUpperCase() != 'DISCONNECTED') {
        try {
          await disconnected.future.timeout(const Duration(seconds: 4));
        } on TimeoutException {
          if (_latestStatus.state.toUpperCase() != 'DISCONNECTED') {
            // یک بار تلاش خودکار؛ کاربر نباید برای تکمیل قطع، دوباره بزند.
            await _engine.stopV2Ray();
            await disconnected.future.timeout(const Duration(seconds: 4));
          }
        }
      }
    } finally {
      await subscription.cancel();
    }
  }
}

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
