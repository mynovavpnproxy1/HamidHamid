import 'package:flutter/services.dart';

import 'storage_service.dart';

class VpnTunnelBridge {
  static const MethodChannel _vpnChannel = MethodChannel('nova_vpn/tunnel');

  final StorageService _storage = StorageService();

  Future<void> syncSelectedAppsToAndroid() async {
    final List<String> selectedApps = await _storage.readSelectedVpnApps();
    await _vpnChannel.invokeMethod<void>(
      'setAllowedApps',
      <String, dynamic>{
        'packages': selectedApps,
      },
    );
  }
}
