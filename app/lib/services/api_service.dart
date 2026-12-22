import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/vpn_server.dart';
import '../storage/secure_storage_service.dart';
import 'auth_service.dart';
import 'device_service.dart';

class ApiService {
  ApiService({
    http.Client? client,
    SecureStorageService? storage,
    String? baseUrl,
  })  : _client = client ?? http.Client(),
        _storage = storage ?? const SecureStorageService(),
        _baseUrl = baseUrl ?? const String.fromEnvironment('API_BASE_URL') {
    _auth = AuthService(
      client: _client,
      deviceService: DeviceService(storage: _storage),
      storage: _storage,
      baseUrl: _baseUrl,
    );
  }

  final http.Client _client;
  final SecureStorageService _storage;
  final String _baseUrl;
  late final AuthService _auth;

  Uri _uri(String path) {
    if (_baseUrl.isEmpty) {
      throw StateError('API_BASE_URL is not configured.');
    }

    final base = Uri.tryParse(_baseUrl);
    if (base == null || !base.hasAuthority) {
      throw StateError('API_BASE_URL is invalid.');
    }

    const localHosts = {'localhost', '127.0.0.1', '10.0.2.2'};
    final localHttp = base.scheme == 'http' && localHosts.contains(base.host);

    if (base.scheme != 'https' && !localHttp) {
      throw StateError('The API must use HTTPS except for local development.');
    }

    return base.resolve(path);
  }

  Future<String> _clientToken() async {
    var token = await _storage.readAccessToken();
    if (token == null || token.trim().isEmpty) {
      try {
        token = await _auth.registerDevice();
      } on AuthException catch (error) {
        throw ApiException(error.message, statusCode: error.statusCode);
      }
    }
    return token;
  }

  Future<http.Response> _authorizedGet(String path) async {
    var token = await _clientToken();
    var response = await _client.get(
      _uri(path),
      headers: {
        'Authorization': 'Bearer $token',
        'Cache-Control': 'no-store',
      },
    ).timeout(const Duration(seconds: 15));

    if (response.statusCode == 401) {
      await _storage.clearAccessToken();
      try {
        token = await _auth.registerDevice();
      } on AuthException catch (error) {
        throw ApiException(error.message, statusCode: error.statusCode);
      }
      response = await _client.get(
        _uri(path),
        headers: {
          'Authorization': 'Bearer $token',
          'Cache-Control': 'no-store',
        },
      ).timeout(const Duration(seconds: 15));
    }
    return response;
  }

  Future<List<VpnServer>> fetchServers() async {
    final response = await _client.get(
      _uri('/api/v1/servers'),
      headers: const {'Cache-Control': 'no-store'},
    ).timeout(const Duration(seconds: 15));

    if (response.statusCode != 200) {
      throw ApiException('Server list unavailable.');
    }

    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic> || decoded['servers'] is! List) {
      throw const FormatException('Invalid server-list response.');
    }

    final manualServers = (decoded['servers'] as List)
        .map((item) =>
            VpnServer.fromJson(Map<String, dynamic>.from(item as Map)))
        .toList(growable: true);

    return manualServers;
  }

  Future<List<String>> fetchAnnouncements() async {
    final response = await _client.get(
      _uri('/api/v1/home-content'),
      headers: const {'Cache-Control': 'no-store'},
    ).timeout(const Duration(seconds: 15));

    if (response.statusCode != 200) {
      throw ApiException('Announcements unavailable.');
    }

    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic> ||
        decoded['announcements'] is! List) {
      throw const FormatException('Invalid announcements response.');
    }

    return (decoded['announcements'] as List)
        .whereType<Map>()
        .map((item) => item['message'])
        .whereType<String>()
        .map((message) => message.trim())
        .where((message) => message.isNotEmpty)
        .toList(growable: false);
  }

  Future<String> fetchServerConfig(String serverId) async {
    final path = '/api/v1/servers/${Uri.encodeComponent(serverId)}/config';
    final response = await _authorizedGet(path);

    if (response.statusCode == 403) {
      throw const ApiException(
        'This device is awaiting administrator approval.',
        statusCode: 403,
      );
    }

    if (response.statusCode != 200) {
      throw ApiException(
        'Server profile unavailable (${response.statusCode}).',
        statusCode: response.statusCode,
      );
    }

    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic> ||
        decoded['config'] is! String ||
        (decoded['config'] as String).trim().isEmpty) {
      throw const FormatException('Invalid profile response.');
    }

    return decoded['config'] as String;
  }

  void close() => _client.close();
}

class ApiException implements Exception {
  const ApiException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}
