import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_v2ray_client/flutter_v2ray.dart';

import '../models/vpn_server.dart';
import '../services/api_service.dart';
import '../services/connection_failover.dart';
import '../services/storage_service.dart';
import '../services/vpn_service.dart';
import 'server_list_screen.dart';
import 'settings_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

enum _ConnectionUi { disconnected, connecting, connected, disconnecting, error }

class _HomeScreenState extends State<HomeScreen>
    with TickerProviderStateMixin {
  final ApiService _api = ApiService();
  final StorageService _storage = StorageService();
  final VpnService _vpn = VpnService();
  late final AnimationController _pulseController;
  late final AnimationController _globeRotationController;

  StreamSubscription<V2RayStatus>? _statusSubscription;
  _ConnectionUi _connection = _ConnectionUi.disconnected;
  VpnServer? _activeServer;
  VpnServer? _preferredServer;
  String _language = 'fa';
  bool _lightTheme = false;
  String _duration = '00:00';
  static const Duration _autoDisconnectLimit = Duration(hours: 2);
  DateTime? _sessionStartedAt;
  Timer? _countdownTimer;
  int _uploadSpeed = 0;
  int _downloadSpeed = 0;
  int _uploadedBytes = 0;
  int _downloadedBytes = 0;
  int? _pingMs;
  String? _message;
  bool _busy = false;
  bool _failoverRunning = false;
  bool _restoredVerificationRunning = false;
  bool _cancelRequested = false;
  bool _selectedFavorite = false;
  int _currentAttempt = 0;
  int _attemptCount = 0;

  bool get _fa => _language == 'fa';
  bool get _connected => _connection == _ConnectionUi.connected;

  @override
  void initState() {
    super.initState();
    _globeRotationController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 16),
    )..repeat();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2400),
    )..repeat(reverse: true);
    _storage.readLanguage().then((language) {
      if (mounted) setState(() => _language = language);
    });
    _storage.readLightTheme().then((enabled) {
      if (mounted) setState(() => _lightTheme = enabled);
    });
    _statusSubscription = _vpn.statusChanges.listen(_onEngineStatus);
    _onEngineStatus(_vpn.currentStatus);
  }


  void _startCountdown() {
    if (_sessionStartedAt != null) return;
    _sessionStartedAt = DateTime.now();
    _updateCountdown();
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      _updateCountdown();
    });
  }

  void _updateCountdown() {
    if (!mounted || _sessionStartedAt == null) return;
    final remaining =
        _autoDisconnectLimit - DateTime.now().difference(_sessionStartedAt!);
    final seconds = remaining.isNegative ? 0 : remaining.inSeconds;
    final minutesText = (seconds ~/ 60).toString().padLeft(2, '0');
    final secondsText = (seconds % 60).toString().padLeft(2, '0');
    final value = '$minutesText:$secondsText';
    if (_duration != value) {
      setState(() => _duration = value);
    }
  }

  void _resetCountdown() {
    _countdownTimer?.cancel();
    _countdownTimer = null;
    _sessionStartedAt = null;
    _duration = '00:00';
  }

  void _onEngineStatus(V2RayStatus status) {
    if (!mounted) return;
    final nativeConnected = status.state.toUpperCase() == 'CONNECTED';
    if (nativeConnected) _startCountdown();
    if (status.state.toUpperCase() == 'DISCONNECTED') _resetCountdown();
    setState(() {
      _uploadSpeed = status.uploadSpeed;
      _downloadSpeed = status.downloadSpeed;
      _uploadedBytes = status.upload;
      _downloadedBytes = status.download;
      switch (status.state.toUpperCase()) {
        case 'CONNECTED':
          // Native CONNECTED is not enough: the service-level HTTPS probe
          // must finish before the UI reports a working VPN session.
          if (_connection != _ConnectionUi.connected &&
              _connection != _ConnectionUi.disconnecting) {
            _connection = _ConnectionUi.connecting;
            _message =
                _fa ? 'در حال بررسی عبور ترافیک…' : 'Verifying VPN traffic…';
          }
          // The UI shows the remaining two-hour session allowance, not elapsed time.
          break;
        case 'CONNECTING':
          if (_connection != _ConnectionUi.connected &&
              _connection != _ConnectionUi.disconnecting) {
            _connection = _ConnectionUi.connecting;
          }
          break;
        case 'DISCONNECTING':
          _connection = _ConnectionUi.disconnecting;
          break;
        case 'DISCONNECTED':
          if (!_failoverRunning || _connection == _ConnectionUi.disconnecting) {
            _connection = _ConnectionUi.disconnected;
            _duration = '120:00';
            _uploadSpeed = 0;
            _downloadSpeed = 0;
            _uploadedBytes = 0;
            _downloadedBytes = 0;
            _pingMs = null;
            _activeServer = null;
          }
          break;
        case 'ERROR':
          if (!_failoverRunning) {
            _connection = _ConnectionUi.error;
            _message = _fa
                ? 'موتور VPN اتصال را برقرار نکرد.'
                : 'VPN engine failed to connect.';
          }
          break;
      }
    });

    // Restored sessions must pass the same data-plane gate. A fresh
    // connection is already being verified inside VpnService.connect().
    if (nativeConnected &&
        !_busy &&
        !_connected &&
        !_restoredVerificationRunning) {
      _restoredVerificationRunning = true;
      unawaited(_verifyRestoredConnection());
    }
  }

  Future<void> _verifyRestoredConnection() async {
    try {
      await _vpn.verifyActiveDataPlane();
      if (!mounted || _busy) return;
      setState(() {
        _connection = _ConnectionUi.connected;
        _message = null;
      });
      unawaited(_refreshConnectedPing());
    } catch (_) {
      try {
        await _vpn.disconnect();
      } catch (_) {
        // Keep the UI in an error state even if shutdown also fails.
      }
      if (mounted) {
        setState(() {
          _connection = _ConnectionUi.error;
          _message = _fa
              ? 'ترافیک تونل تأیید نشد؛ اتصال قطع شد.'
              : 'VPN traffic could not be verified; connection was stopped.';
        });
      }
    } finally {
      _restoredVerificationRunning = false;
    }
  }

  Future<void> _refreshConnectedPing() async {
    try {
      final delay = await _vpn.getConnectedServerDelay();
      if (mounted && _connected) {
        setState(() => _pingMs = delay >= 0 ? delay : null);
      }
    } catch (_) {
      if (mounted && _connected) setState(() => _pingMs = null);
    }
  }

  String _formatRate(int bytesPerSecond) {
    if (bytesPerSecond < 1024) return '$bytesPerSecond B/s';
    if (bytesPerSecond < 1024 * 1024) {
      return '${(bytesPerSecond / 1024).toStringAsFixed(1)} KB/s';
    }
    return '${(bytesPerSecond / (1024 * 1024)).toStringAsFixed(2)} MB/s';
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }

  @override
  void dispose() {
    _countdownTimer?.cancel();
    _pulseController.dispose();
    _globeRotationController.dispose();
    _statusSubscription?.cancel();
    _api.close();
    super.dispose();
  }

  Future<void> _chooseServer() async {
    if (_busy || _connected) return;
    final selected = await Navigator.of(context).push<VpnServer>(
      MaterialPageRoute(
        builder: (_) => ServerListScreen(language: _language),
      ),
    );
    if (!mounted) return;
    if (selected == null) {
      await _storage.writeServerId('');
      if (!mounted) return;
      setState(() {
        _preferredServer = null;
        _selectedFavorite = false;
        _message = null;
      });
      return;
    }
    await _storage.writeServerId(selected.id);
    final favorites = await _storage.readFavoriteServerIds();
    if (mounted) {
      setState(() {
        _preferredServer = selected;
        _selectedFavorite = favorites.contains(selected.id);
        _message = null;
      });
    }
  }

  Future<void> _toggleConnection() async {
    if (_busy) return;
    if (_connected) {
      await _disconnect();
    } else {
      await _connectWithFallback();
    }
  }

  Future<void> _disconnect() async {
    setState(() {
      _busy = true;
      _connection = _ConnectionUi.disconnecting;
      _message = null;
    });
    try {
      await _vpn.disconnect();
      if (mounted) {
        setState(() {
          _connection = _ConnectionUi.disconnected;
          _activeServer = null;
          _resetCountdown();
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _connection = _ConnectionUi.error;
          _message = _fa ? 'قطع اتصال انجام نشد.' : 'Could not disconnect.';
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _connectWithFallback() async {
    _cancelRequested = false;
    setState(() {
      _busy = true;
      _failoverRunning = true;
      _connection = _ConnectionUi.connecting;
      _message =
          _fa ? 'در حال دریافت فهرست سرورها…' : 'Loading available servers…';
      _currentAttempt = 0;
      _attemptCount = 0;
    });

    try {
      // Fresh metadata is fetched each time so owner changes need no APK update.
      final servers = await _api.fetchServers();
      if (_cancelRequested) throw const _ConnectionCancelledException();
      if (!mounted) return;
      if (servers.isEmpty) {
        setState(() {
          _connection = _ConnectionUi.error;
          _message = _fa
              ? 'در حال حاضر سرور فعالی وجود ندارد.'
              : 'No active servers are currently available.';
        });
        return;
      }

      final savedId = await _storage.readServerId();
      if (_cancelRequested) throw const _ConnectionCancelledException();
      if (!mounted) return;
      final preferredId = _preferredServer?.id ?? savedId;
      final savedServer = servers.where((server) => server.id == preferredId);
      final selectedServer =
          _preferredServer ?? (savedServer.isEmpty ? null : savedServer.first);
      final selectedCountryCode = selectedServer?.countryCode;
      bool sameSelectedCity(VpnServer server) {
        if (selectedServer == null) return true;
        final selectedEn =
            (selectedServer.locationNameEn ?? '').trim().toLowerCase();
        final candidateEn = (server.locationNameEn ?? '').trim().toLowerCase();
        if (selectedEn.isNotEmpty && candidateEn.isNotEmpty) {
          return selectedEn == candidateEn;
        }
        final selectedFa =
            (selectedServer.locationNameFa ?? '').trim().toLowerCase();
        final candidateFa = (server.locationNameFa ?? '').trim().toLowerCase();
        if (selectedFa.isNotEmpty && candidateFa.isNotEmpty) {
          return selectedFa == candidateFa;
        }
        return (selectedEn.isNotEmpty && selectedEn == candidateEn) ||
            (selectedFa.isNotEmpty && selectedFa == candidateFa);
      }

      final countryServers = selectedCountryCode == null
          ? servers
          : servers
              .where((server) =>
                  server.locationVerified &&
                  server.countryCode == selectedCountryCode &&
                  sameSelectedCity(server))
              .toList();
      if (countryServers.isEmpty) {
        setState(() {
          _connection = _ConnectionUi.error;
          _message = _fa
              ? 'برای این کشور در حال حاضر سرور فعالی وجود ندارد.'
              : 'No active servers are available for this location.';
        });
        return;
      }
      final candidates = <VpnServer>[
        ...countryServers.where((server) => server.id == preferredId),
        ...countryServers.where((server) => server.id != preferredId),
      ];
      _attemptCount = candidates.length;

      final connectedServer = await connectWithFallback<VpnServer>(
        candidates: candidates,
        isFatal: (error) =>
            _cancelRequested ||
            error is ApiException ||
            error is VpnPermissionException,
        onAttempt: (server, index) {
          if (!mounted) return;
          setState(() {
            _currentAttempt = index + 1;
            _activeServer = server;
            _connection = _ConnectionUi.connecting;
            _message = index == 0
                ? (_fa ? 'در حال اتصال…' : 'Connecting…')
                : (_fa ? 'تلاش با سرور بعدی…' : 'Trying the next server…');
          });
        },
        attempt: (server) async {
          // Profile remains transient and is requested only for this attempt.
          if (_cancelRequested) throw const _ConnectionCancelledException();
          final profile = await _api.fetchServerConfig(server.id);
          if (_cancelRequested) throw const _ConnectionCancelledException();
          await _vpn.connect(profile: profile, remark: server.name);
        },
      );

      if (_cancelRequested) throw const _ConnectionCancelledException();
      await _storage.writeServerId(connectedServer.id);
      final favorites = await _storage.readFavoriteServerIds();
      if (mounted) {
        setState(() {
          _activeServer = connectedServer;
          _preferredServer = connectedServer;
          _selectedFavorite = favorites.contains(connectedServer.id);
          _connection = _ConnectionUi.connected;
          _message = null;
        });
        unawaited(_refreshConnectedPing());
      }
    } on _ConnectionCancelledException {
      if (mounted) {
        setState(() {
          _connection = _ConnectionUi.disconnected;
          _activeServer = null;
          _message = null;
        });
      }
    } on VpnPermissionException {
      if (mounted) {
        setState(() {
          _connection = _ConnectionUi.disconnected;
          _message = _fa ? 'مجوز VPN داده نشد.' : 'VPN permission was denied.';
        });
      }
    } on ApiException catch (error) {
      if (mounted) {
        setState(() {
          _connection = _ConnectionUi.error;
          _message = error.statusCode == 403
              ? (_fa
                  ? 'این دستگاه ثبت شده و منتظر تأیید مدیر است. پس از تأیید دوباره اتصال را بزنید.'
                  : 'This device is registered and awaiting administrator approval. Try connecting again after approval.')
              : (_fa
                  ? 'دریافت امن پروفایل از سمت سرویس در دسترس نیست.'
                  : 'Secure profile delivery is unavailable from the service.');
        });
      }
    } on AllCandidatesFailedException catch (error) {
      if (mounted) {
        setState(() {
          _connection = _ConnectionUi.error;
          _activeServer = null;
          _message = _fa
              ? 'اتصال به هیچ‌یک از ${error.attemptedCount} سرور برقرار نشد.'
              : 'Could not connect to any of the ${error.attemptedCount} servers.';
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _connection = _cancelRequested
              ? _ConnectionUi.disconnected
              : _ConnectionUi.error;
          _activeServer = null;
          _message = _cancelRequested
              ? null
              : (_fa ? 'اتصال VPN برقرار نشد.' : 'VPN connection failed.');
        });
      }
    } finally {
      _cancelRequested = false;
      _failoverRunning = false;
      if (mounted) setState(() => _busy = false);
    }
  }

  String get _stateLabel => switch (_connection) {
        _ConnectionUi.disconnected => _fa ? 'قطع' : 'Disconnected',
        _ConnectionUi.connecting => _fa ? 'در حال اتصال' : 'Connecting',
        _ConnectionUi.connected => _fa ? 'متصل' : 'Connected',
        _ConnectionUi.disconnecting => _fa ? 'در حال قطع' : 'Disconnecting',
        _ConnectionUi.error => _fa ? 'خطا' : 'Error',
      };

  String _flag(String? code) {
    if (code == null || code.length != 2) return '🌐';
    final normalized = code.toUpperCase();
    if (!RegExp(r'^[A-Z]{2}$').hasMatch(normalized)) return '🌐';
    return String.fromCharCodes(
      normalized.codeUnits.map((unit) => 0x1F1E6 + unit - 0x41),
    );
  }

  VpnServer? get _displayServer => _activeServer ?? _preferredServer;

  Future<void> _toggleSelectedFavorite() async {
    final selected = _displayServer;
    if (selected == null) return;
    final favorite = await _storage.toggleFavoriteServer(selected.id);
    if (mounted) setState(() => _selectedFavorite = favorite);
  }

  Future<void> _cancelConnection() async {
    if (!_busy || _connection != _ConnectionUi.connecting) return;
    _cancelRequested = true;
    if (mounted) {
      setState(() {
        _message = _fa ? 'در حال لغو اتصال…' : 'Cancelling connection…';
      });
    }
    try {
      await _vpn.disconnect();
    } catch (_) {
      // The in-flight attempt observes the cancellation flag and exits.
    }
  }

  Widget _buildConnectingPage() {
    final selected = _activeServer;
    final progress = _attemptCount > 0
        ? (_currentAttempt / _attemptCount).clamp(0.0, 1.0).toDouble()
        : null;
    return Scaffold(
      backgroundColor: const Color(0xFF071020),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
          child: Column(
            children: [
              Row(
                children: [
                  IconButton(
                    tooltip: _fa ? 'لغو اتصال' : 'Cancel connection',
                    onPressed: _cancelConnection,
                    icon: const Icon(Icons.close_rounded,
                        color: Color(0xFFB8B7C0)),
                  ),
                  const Spacer(),
                  const Text('NOVA VPN  ·  0.1.0',
                      style: TextStyle(color: Color(0xFF686773), fontSize: 10)),
                ],
              ),
              const Spacer(),
              AnimatedBuilder(
                animation: _globeRotationController,
                builder: (context, child) => Transform.rotate(
                  angle: _globeRotationController.value * math.pi * 2,
                  child: child,
                ),
                child: Container(
                  width: 218,
                  height: 218,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF168BFF).withValues(alpha: .24),
                        blurRadius: 42,
                        spreadRadius: 5,
                      ),
                      BoxShadow(
                        color: const Color(0xFF8A42FF).withValues(alpha: .14),
                        blurRadius: 58,
                        spreadRadius: 10,
                      ),
                    ],
                  ),
                  child: const CustomPaint(
                    painter: _EarthGlobePainter(),
                  ),
                ),
              ),
              const SizedBox(height: 28),
              const Text('NOVA VPN',
                  style: TextStyle(
                    color: Color(0xFF5E91FF),
                    fontSize: 27,
                    fontWeight: FontWeight.w900,
                    fontStyle: FontStyle.italic,
                  )),
              const SizedBox(height: 22),
              Text(_fa ? 'در حال اتصال' : 'Connecting',
                  style: const TextStyle(
                      color: Color(0xFF4C91FF),
                      fontSize: 14,
                      fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    selected?.name ?? (_fa ? 'Auto Location' : 'Auto Location'),
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 19,
                        fontWeight: FontWeight.w700),
                  ),
                  if (selected != null) ...[
                    const SizedBox(width: 9),
                    Text(_flag(selected.countryCode),
                        style: const TextStyle(fontSize: 20)),
                  ],
                ],
              ),
              const SizedBox(height: 14),
              Text(
                _message ??
                    (_fa
                        ? 'در حال آماده‌سازی اتصال…'
                        : 'Preparing connection…'),
                textAlign: TextAlign.center,
                style: const TextStyle(color: Color(0xFF9B99A5), fontSize: 12),
              ),
              const SizedBox(height: 14),
              SizedBox(
                width: 150,
                child: LinearProgressIndicator(
                  value: progress,
                  minHeight: 4,
                  backgroundColor: const Color(0xFF20202A),
                  color: const Color(0xFF42C9E8),
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
              if (_attemptCount > 0) ...[
                const SizedBox(height: 8),
                Text(
                  _fa
                      ? 'تلاش $_currentAttempt از $_attemptCount'
                      : 'Attempt $_currentAttempt of $_attemptCount',
                  style:
                      const TextStyle(color: Color(0xFF85838E), fontSize: 10),
                ),
              ],
              const Spacer(),
              Container(
                width: double.infinity,
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
                decoration: BoxDecoration(
                  color: const Color(0xFF191820),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFF383640)),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(Icons.hourglass_bottom_rounded,
                        color: Color(0xFFFFC34D), size: 17),
                    const SizedBox(width: 9),
                    Flexible(
                      child: Text(
                        _fa
                            ? 'لطفاً تا پایان اتصال در این صفحه بمانید'
                            : 'Please stay on this page while connecting',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                            color: Color(0xFFFFC34D), fontSize: 11),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_connection == _ConnectionUi.connecting) {
      return Directionality(
        textDirection: _fa ? TextDirection.rtl : TextDirection.ltr,
        child: _buildConnectingPage(),
      );
    }

    final selected = _displayServer;
    final selectedName = selected?.name.trim().isNotEmpty == true
        ? selected!.name
        : (_fa ? 'Auto Location' : 'Auto Location');

    return Directionality(
      textDirection: _fa ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        backgroundColor:
            _lightTheme ? const Color(0xFFF2F6FC) : const Color(0xFF0B0A10),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 16),
            child: Column(
              children: [
                Row(
                  children: [
                    IconButton(
                      tooltip: _fa ? 'تنظیمات' : 'Settings',
                      onPressed: () async {
                        await Navigator.of(context).push(
                          MaterialPageRoute(
                              builder: (_) => const SettingsScreen()),
                        );
                        final language = await _storage.readLanguage();
                        final lightTheme = await _storage.readLightTheme();
                        if (mounted) {
                          setState(() {
                            _language = language;
                            _lightTheme = lightTheme;
                          });
                        }
                      },
                      icon: const Icon(Icons.tune_rounded,
                          color: Color(0xFFB9C9E4), size: 25),
                    ),
                    const Spacer(),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text('NOVA VPN',
                            style: TextStyle(
                                color: _lightTheme
                                    ? const Color(0xFF20334D)
                                    : const Color(0xFFF0F4FF),
                                fontSize: 23,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 1.2)),
                        const SizedBox(height: 4),
                        Text(
                          _fa
                              ? 'خصوصی  •  سریع  •  امن'
                              : 'PRIVATE  •  FAST  •  SECURE',
                          style: const TextStyle(
                              color: Color(0xFF788CAB),
                              fontSize: 9,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 1.5),
                        ),
                      ],
                    ),
                    const SizedBox(width: 12),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(15),
                      child: Image.asset(
                        _lightTheme
                            ? 'assets/brand/nova_logo_new.jpg'
                            : 'assets/brand/nova_logo_dark.jpg',
                        width: 52,
                        height: 52,
                        fit: BoxFit.cover,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 22),
                const Text(
                  'NOVA VPN',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Color(0xFF5C8FFF),
                    fontSize: 34,
                    fontWeight: FontWeight.w900,
                    fontStyle: FontStyle.italic,
                    letterSpacing: -.8,
                  ),
                ),
                if (_connected) ...[
                  const SizedBox(height: 7),
                  Text(
                    _duration,
                    style: const TextStyle(
                        color: Color(0xFF8F8D99),
                        fontSize: 11,
                        fontFeatures: [FontFeature.tabularFigures()]),
                  ),
                ],
                const SizedBox(height: 24),
                AnimatedBuilder(
                  animation: _pulseController,
                  builder: (context, child) {
                    final pulse = _pulseController.value;
                    return GestureDetector(
                      onTap: _busy ? null : _toggleConnection,
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 260),
                        width: 184,
                        height: 68,
                        padding: const EdgeInsets.all(5),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(48),
                          color: _connected ? null : const Color(0xFF101D32),
                          gradient: _connected
                              ? const LinearGradient(
                                  colors: [
                                    Color(0xFF477EFF),
                                    Color(0xFF25C6D5)
                                  ],
                                )
                              : null,
                          border: Border.all(
                            color: _connected
                                ? const Color(0xFF4D9AFF)
                                : const Color(0xFF344B70),
                            width: 1.5,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: const Color(0xFF367CFF)
                                  .withValues(alpha: .07 + (pulse * .11)),
                              blurRadius: 18 + (pulse * 18),
                              spreadRadius: 1 + (pulse * 2),
                            ),
                          ],
                        ),
                        child: AnimatedAlign(
                          duration: const Duration(milliseconds: 260),
                          curve: Curves.easeOutCubic,
                          alignment: _connected
                              ? Alignment.centerRight
                              : Alignment.centerLeft,
                          child: Container(
                            width: 58,
                            height: 58,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: _lightTheme
                                  ? const Color(0xFFFFFFFF)
                                  : const Color(0xFFECEBF0),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: .22),
                                  blurRadius: 12,
                                  offset: const Offset(0, 3),
                                ),
                              ],
                            ),
                            child: const Icon(
                              Icons.power_settings_new_rounded,
                              color: Color(0xFF3B3A44),
                              size: 31,
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
                const SizedBox(height: 14),
                Text(
                  _connected ? (_fa ? 'متصل' : 'Connected') : _stateLabel,
                  style: TextStyle(
                    color: _connected
                        ? const Color(0xFF159B70)
                        : (_lightTheme
                            ? const Color(0xFF263B59)
                            : const Color(0xFFB8B6C1)),
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 16),
                Expanded(
                  child: Container(
                    width: double.infinity,
                    constraints: const BoxConstraints(minHeight: 92),
                    decoration: BoxDecoration(
                      color: _lightTheme
                          ? const Color(0xFFFFFFFF)
                          : const Color(0xFF14131A),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                          color: _lightTheme
                              ? const Color(0xFFD5E0EF)
                              : const Color(0xFF24232C)),
                    ),
                    child: Center(
                      child: Text(
                        _fa ? 'جایگاه تبلیغات NOVA' : 'NOVA ad placement',
                        style: const TextStyle(
                            color: Color(0xFF45444E), fontSize: 11),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
                  decoration: BoxDecoration(
                    color: const Color(0xB91B1A22),
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(color: const Color(0xFF34323D)),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: .28),
                        blurRadius: 18,
                        offset: const Offset(0, -4),
                      ),
                    ],
                  ),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              _fa ? 'انتخاب سرور' : 'Select server',
                              style: const TextStyle(
                                  color: Color(0xFFAAA8B3), fontSize: 10),
                            ),
                          ),
                          const Icon(Icons.list_alt_rounded,
                              color: Color(0xFF8C8A96), size: 17),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Material(
                        color: const Color(0xFF0E0D14),
                        borderRadius: BorderRadius.circular(30),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(30),
                          onTap: _busy || _connected ? null : _chooseServer,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 9, vertical: 7),
                            child: Row(
                              children: [
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  tooltip: _fa ? 'علاقه‌مندی' : 'Favorite',
                                  onPressed: selected == null
                                      ? null
                                      : _toggleSelectedFavorite,
                                  icon: Icon(
                                    _selectedFavorite
                                        ? Icons.star_rounded
                                        : Icons.star_border_rounded,
                                    color: _selectedFavorite
                                        ? const Color(0xFFFFC83D)
                                        : const Color(0xFF777680),
                                    size: 20,
                                  ),
                                ),
                                const SizedBox(width: 2),
                                Expanded(
                                  child: Text(
                                    selectedName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                        color: _lightTheme
                                            ? const Color(0xFF243650)
                                            : const Color(0xFFE9E8EE),
                                        fontSize: 14,
                                        fontWeight: FontWeight.w700),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(_flag(selected?.countryCode),
                                    style: const TextStyle(fontSize: 22)),
                              ],
                            ),
                          ),
                        ),
                      ),
                      if (_connected) ...[
                        const SizedBox(height: 10),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                          children: [
                            _ConnectionMetric(
                              label: _fa ? 'دریافت' : 'Download',
                              value: _formatRate(_downloadSpeed),
                              icon: Icons.south_rounded,
                            ),
                            _ConnectionMetric(
                              label: _fa ? 'ارسال' : 'Upload',
                              value: _formatRate(_uploadSpeed),
                              icon: Icons.north_rounded,
                            ),
                            _ConnectionMetric(
                              label: _fa ? 'پینگ' : 'Ping',
                              value: _pingMs == null ? '—' : '$_pingMs ms',
                              icon: Icons.speed_rounded,
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          _fa
                              ? 'دریافت کل: ${_formatBytes(_downloadedBytes)}  ·  ارسال کل: ${_formatBytes(_uploadedBytes)}'
                              : 'Downloaded: ${_formatBytes(_downloadedBytes)}  ·  Uploaded: ${_formatBytes(_uploadedBytes)}',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                              color: Color(0xFF777680), fontSize: 10),
                        ),
                      ],
                    ],
                  ),
                ),
                if (_message != null) ...[
                  const SizedBox(height: 10),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFF30202A),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFF754052)),
                    ),
                    child: Text(
                      _message!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                          color: Color(0xFFFFC5D0), fontSize: 11, height: 1.4),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ConnectionCancelledException implements Exception {
  const _ConnectionCancelledException();
}

class _ConnectionMetric extends StatelessWidget {
  const _ConnectionMetric({
    required this.label,
    required this.value,
    required this.icon,
  });

  final String label;
  final String value;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 18, color: const Color(0xFF69A0FF)),
          const SizedBox(height: 5),
          Text(value,
              style:
                  const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
          const SizedBox(height: 3),
          Text(label,
              style: const TextStyle(fontSize: 11, color: Colors.white54)),
        ],
      );
}


class _EarthGlobePainter extends CustomPainter {
  const _EarthGlobePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final center = rect.center;
    final radius = size.width * .47;
    final globe = Path()..addOval(Rect.fromCircle(center: center, radius: radius));

    canvas.drawCircle(
      center,
      radius + 3,
      Paint()
        ..shader = const RadialGradient(
          colors: [Color(0xFFB8F8FF), Color(0xFF238EFF), Color(0x007A42FF)],
          stops: [0.86, 0.94, 1],
        ).createShader(Rect.fromCircle(center: center, radius: radius + 5)),
    );
    canvas.save();
    canvas.clipPath(globe);

    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(-.28, -.34),
          radius: .96,
          colors: [
            Color(0xFF42D8FF),
            Color(0xFF0875D9),
            Color(0xFF062B70),
            Color(0xFF020D2B),
          ],
          stops: [0, .34, .76, 1],
        ).createShader(Rect.fromCircle(center: center, radius: radius)),
    );

    final sx = size.width / 218;
    final sy = size.height / 218;
    canvas.save();
    canvas.translate(center.dx - radius, center.dy - radius);
    canvas.scale((radius * 2) / 200);

    final landPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFFB9F5C2), Color(0xFF39C99A), Color(0xFF087B75)],
      ).createShader(const Rect.fromLTWH(0, 0, 200, 200))
      ..style = PaintingStyle.fill;

    final northAmerica = Path()
      ..moveTo(18, 38)
      ..lineTo(31, 25)
      ..lineTo(51, 22)
      ..lineTo(62, 31)
      ..lineTo(57, 43)
      ..lineTo(66, 51)
      ..lineTo(58, 64)
      ..lineTo(49, 69)
      ..lineTo(45, 85)
      ..lineTo(34, 79)
      ..lineTo(29, 65)
      ..lineTo(19, 58)
      ..lineTo(14, 46)
      ..close();
    final southAmerica = Path()
      ..moveTo(53, 88)
      ..lineTo(67, 91)
      ..lineTo(73, 106)
      ..lineTo(68, 122)
      ..lineTo(64, 140)
      ..lineTo(57, 166)
      ..lineTo(50, 151)
      ..lineTo(48, 132)
      ..lineTo(43, 116)
      ..lineTo(47, 101)
      ..close();
    final europeAfricaAsia = Path()
      ..moveTo(91, 42)
      ..lineTo(104, 32)
      ..lineTo(119, 35)
      ..lineTo(129, 30)
      ..lineTo(147, 37)
      ..lineTo(166, 35)
      ..lineTo(184, 48)
      ..lineTo(179, 62)
      ..lineTo(162, 65)
      ..lineTo(153, 77)
      ..lineTo(139, 73)
      ..lineTo(128, 83)
      ..lineTo(119, 72)
      ..lineTo(105, 72)
      ..lineTo(97, 60)
      ..close()
      ..moveTo(105, 78)
      ..lineTo(124, 77)
      ..lineTo(137, 91)
      ..lineTo(132, 112)
      ..lineTo(122, 135)
      ..lineTo(111, 145)
      ..lineTo(103, 128)
      ..lineTo(99, 108)
      ..lineTo(92, 94)
      ..close()
      ..moveTo(166, 89)
      ..lineTo(180, 85)
      ..lineTo(190, 96)
      ..lineTo(184, 111)
      ..lineTo(174, 108)
      ..close();

    canvas.drawPath(northAmerica, landPaint);
    canvas.drawPath(southAmerica, landPaint);
    canvas.drawPath(europeAfricaAsia, landPaint);

    final coast = Paint()
      ..color = const Color(0xFFCBFFE5).withValues(alpha: .55)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1;
    canvas.drawPath(northAmerica, coast);
    canvas.drawPath(southAmerica, coast);
    canvas.drawPath(europeAfricaAsia, coast);

    final lightPaint = Paint()..color = const Color(0xFFFFD98A);
    for (final p in <Offset>[
      const Offset(38, 42), const Offset(47, 49), const Offset(55, 55),
      const Offset(112, 52), const Offset(121, 55), const Offset(129, 61),
      const Offset(118, 91), const Offset(125, 101), const Offset(115, 113),
      const Offset(150, 51), const Offset(160, 57), const Offset(174, 50),
    ]) {
      canvas.drawCircle(p, 1.15, lightPaint);
    }

    final cloudPaint = Paint()
      ..color = const Color(0xFFD8F7FF).withValues(alpha: .58)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 3.2;
    final cloudPaint2 = Paint()
      ..color = const Color(0xFFFFFFFF).withValues(alpha: .27)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 1.4;
    final clouds = Path()
      ..moveTo(12, 72)
      ..cubicTo(32, 57, 43, 72, 58, 66)
      ..cubicTo(76, 59, 83, 72, 94, 67)
      ..moveTo(92, 20)
      ..cubicTo(112, 31, 120, 19, 139, 26)
      ..cubicTo(151, 31, 161, 24, 178, 33)
      ..moveTo(72, 151)
      ..cubicTo(91, 140, 101, 151, 115, 145)
      ..cubicTo(130, 139, 141, 147, 155, 140)
      ..moveTo(23, 119)
      ..cubicTo(41, 108, 48, 119, 61, 112);
    canvas.drawPath(clouds, cloudPaint);
    canvas.drawPath(clouds, cloudPaint2);

    final gridPaint = Paint()
      ..color = const Color(0xFF8FEAFF).withValues(alpha: .17)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    canvas.drawOval(const Rect.fromLTWH(4, 48, 192, 104), gridPaint);
    canvas.drawOval(const Rect.fromLTWH(31, 4, 138, 192), gridPaint);
    canvas.restore();

    final shade = Paint()
      ..shader = const RadialGradient(
        center: Alignment(-.5, -.55),
        radius: 1.1,
        colors: [Color(0x00FFFFFF), Color(0x00102050), Color(0xB800061D)],
        stops: [0, .56, 1],
      ).createShader(Rect.fromCircle(center: center, radius: radius));
    canvas.drawCircle(center, radius, shade);
    canvas.restore();

    final rim = Paint()
      ..color = const Color(0xFF8AEFFF).withValues(alpha: .8)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.3;
    canvas.drawCircle(center, radius, rim);
    final orbit = Paint()
      ..color = const Color(0xFF6D82FF).withValues(alpha: .55)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1;
    canvas.drawOval(
      Rect.fromCenter(
        center: center,
        width: size.width * .99,
        height: size.height * .34,
      ),
      orbit,
    );
  }

  @override
  bool shouldRepaint(covariant _EarthGlobePainter oldDelegate) => false;
}
