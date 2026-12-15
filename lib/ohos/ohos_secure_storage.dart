// SPDX-License-Identifier: GPL-3.0-or-later

import 'package:flutter/services.dart';

/// Direct MethodChannel bridge to `SecureStoragePlugin.ets` on HarmonyOS.
///
/// `flutter_secure_storage` 11.x throws `UnsupportedError('unsupported_platform')`
/// inside `_selectOptions()` before reaching the MethodChannel when
/// `defaultTargetPlatform` is `TargetPlatform.ohos`. Calling the standard
/// channel directly on OHOS routes straight to HarmonyOS `@kit.AssetStoreKit`.
class OhosSecureStorageBridge {
  static const MethodChannel _channel = MethodChannel(
    'plugins.it_nomads.com/flutter_secure_storage',
  );

  const OhosSecureStorageBridge();

  Future<String?> read({required String key}) async {
    return _channel.invokeMethod<String?>('read', <String, Object>{
      'key': key,
      'options': const <String, String>{},
    });
  }

  Future<void> write({required String key, required String value}) async {
    await _channel.invokeMethod<void>('write', <String, Object>{
      'key': key,
      'value': value,
      'options': const <String, String>{},
    });
  }

  Future<void> delete({required String key}) async {
    await _channel.invokeMethod<void>('delete', <String, Object>{
      'key': key,
      'options': const <String, String>{},
    });
  }
}
