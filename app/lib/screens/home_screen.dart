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

class _HomeScreenState extends State<HomeScreen> with TickerProviderStateMixin {
  final ApiService _api = ApiService();
  final StorageService _storage = StorageService();
  final VpnService _vpn = VpnService();
  late final AnimationController _pulseController;
  late final AnimationController _globeController;

  StreamSubscription<V2RayStatus>? _statusSubscription;
  _ConnectionUi _connection = _ConnectionUi.disconnected;
  VpnServer? _activeServer;
  VpnServer? _preferredServer;
  String _language = 'fa';
  bool _lightTheme = false;
  String _duration = '00:00:00';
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
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2400),
    )..repeat(reverse: true);
    _globeController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 12),
    )..repeat();
    _storage.readLanguage().then((language) {
      if (mounted) setState(() => _language = language);
    });
    _storage.readLightTheme().then((enabled) {
      if (mounted) setState(() => _lightTheme = enabled);
    });
    _statusSubscription = _vpn.statusChanges.listen(_onEngineStatus);
    _onEngineStatus(_vpn.currentStatus);
  }

  void _onEngineStatus(V2RayStatus status) {
    if (!mounted) return;
    final nativeConnected = status.state.toUpperCase() == 'CONNECTED';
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
          _duration = status.duration;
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
            _duration = '00:00:00';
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
    _pulseController.dispose();
    _globeController.dispose();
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
          _duration = '00:00:00';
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
                animation: _globeController,
                builder: (context, child) => Container(
                  width: 224,
                  height: 224,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF2D8CFF).withValues(alpha: .28),
                        blurRadius: 42,
                        spreadRadius: 5,
                      ),
                      BoxShadow(
                        color: const Color(0xFF20D6C7).withValues(alpha: .12),
                        blurRadius: 62,
                        spreadRadius: 10,
                      ),
                    ],
                  ),
                  child: CustomPaint(
                    painter: _RotatingGlobePainter(
                      rotation: _globeController.value * math.pi * 2,
                    ),
                    child: const SizedBox.expand(),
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

class _RotatingGlobePainter extends CustomPainter {
  const _RotatingGlobePainter({required this.rotation});

  final double rotation;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.min(size.width, size.height) * .445;
    final sphere = Rect.fromCircle(center: center, radius: radius);
    final spherePath = Path()..addOval(sphere);

    canvas.drawCircle(
      center.translate(0, radius * .045),
      radius * 1.015,
      Paint()
        ..color = const Color(0xFF06101F).withValues(alpha: .5)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 9),
    );

    canvas.save();
    canvas.clipPath(spherePath);
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(-.34, -.42),
          radius: .98,
          colors: [
            Color(0xFF4BE4E0),
            Color(0xFF168FCB),
            Color(0xFF07508F),
            Color(0xFF031C43),
          ],
          stops: [0, .34, .72, 1],
        ).createShader(sphere),
    );

    final mapPaint = Paint()
      ..color = const Color(0xFF64D68A)
      ..style = PaintingStyle.fill;
    final coastPaint = Paint()
      ..color = const Color(0xFFB4F5B7).withValues(alpha: .72)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.15;

    final continents = <Path>[
      _landPath([
        [-.82, -.52],
        [-.65, -.72],
        [-.43, -.68],
        [-.31, -.52],
        [-.39, -.36],
        [-.29, -.19],
        [-.39, .02],
        [-.48, .23],
        [-.58, .48],
        [-.72, .29],
        [-.76, .02],
        [-.88, -.18],
      ]),
      _landPath([
        [-.39, .14],
        [-.21, .19],
        [-.13, .39],
        [-.22, .62],
        [-.31, .87],
        [-.43, .64],
        [-.48, .38],
      ]),
      _landPath([
        [-.13, -.54],
        [.04, -.69],
        [.27, -.64],
        [.34, -.48],
        [.23, -.34],
        [.13, -.23],
        [.01, -.29],
        [-.09, -.18],
        [-.2, -.28],
      ]),
      _landPath([
        [.02, -.16],
        [.2, -.23],
        [.32, -.08],
        [.28, .12],
        [.18, .32],
        [.11, .57],
        [-.01, .49],
        [-.08, .22],
        [-.15, .02],
      ]),
      _landPath([
        [.28, -.56],
        [.47, -.68],
        [.7, -.59],
        [.87, -.39],
        [.76, -.19],
        [.61, -.12],
        [.54, .08],
        [.39, -.01],
        [.31, -.23],
      ]),
      _landPath([
        [.54, .17],
        [.7, .11],
        [.82, .29],
        [.74, .49],
        [.61, .65],
        [.48, .46],
      ]),
      _landPath([
        [-.02, -.82],
        [.12, -.87],
        [.2, -.79],
        [.1, -.72],
        [-.04, -.73],
      ]),
    ];

    final spinScale = math.cos(rotation);
    final horizontalScale = .2 + .8 * spinScale.abs();
    final drift = math.sin(rotation) * radius * .12;
    canvas.save();
    canvas.translate(center.dx + drift, center.dy);
    canvas.scale(spinScale.isNegative ? -horizontalScale : horizontalScale, 1);
    canvas.translate(-center.dx, -center.dy);
    for (final land in continents) {
      final transformed = _scalePath(land, center, radius);
      canvas.drawPath(transformed, mapPaint);
      canvas.drawPath(transformed, coastPaint);
    }
    canvas.restore();

    final gridPaint = Paint()
      ..color = const Color(0xFFB5F5FF).withValues(alpha: .27)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (final latitude in [-.58, -.3, 0.0, .3, .58]) {
      final y = center.dy + latitude * radius;
      final halfWidth = radius * math.sqrt(1 - latitude * latitude);
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(center.dx, y),
          width: halfWidth * 2,
          height: radius * .18,
        ),
        gridPaint,
      );
    }
    for (var index = 0; index < 4; index++) {
      final phase = rotation + index * math.pi / 4;
      final width = radius * 2 * (.16 + .84 * math.cos(phase).abs());
      canvas.drawOval(
        Rect.fromCenter(
          center: center,
          width: width,
          height: radius * 2,
        ),
        gridPaint,
      );
    }

    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-.42, -.5),
          radius: 1.05,
          colors: [
            Colors.white.withValues(alpha: .28),
            Colors.transparent,
            const Color(0xFF00142F).withValues(alpha: .64),
          ],
          stops: const [0, .48, 1],
        ).createShader(sphere),
    );
    canvas.restore();

    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = const Color(0xFF74DFFF).withValues(alpha: .7)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4,
    );
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius + 5),
      rotation * .35,
      math.pi * 1.22,
      false,
      Paint()
        ..color = const Color(0xFF3B9EFF).withValues(alpha: .42)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );
  }

  Path _landPath(List<List<double>> points) {
    final path = Path();
    for (var index = 0; index < points.length; index++) {
      final point = points[index];
      final offset = Offset(point[0], point[1]);
      if (index == 0) {
        path.moveTo(offset.dx, offset.dy);
      } else {
        path.lineTo(offset.dx, offset.dy);
      }
    }
    return path..close();
  }

  Path _scalePath(Path path, Offset center, double radius) {
    final matrix = Matrix4.identity()
      ..translate(center.dx, center.dy)
      ..scale(radius, radius);
    return path.transform(matrix.storage);
  }

  @override
  bool shouldRepaint(covariant _RotatingGlobePainter oldDelegate) =>
      oldDelegate.rotation != rotation;
}
