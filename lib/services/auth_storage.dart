// SPDX-License-Identifier: GPL-3.0-or-later

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../models/auth_session.dart';
import '../ohos/ohos_bridge.dart';
import '../ohos/ohos_secure_storage.dart';

class AuthStorage {
  static const _baseUrlKey = 'base_url';
  static const _accessTokenKey = 'access_token';
  static const _scopeKey = 'scope';

  static const _pendingBaseUrlKey = 'pending_base_url';
  static const _pendingClientIdKey = 'pending_client_id';
  static const _pendingRedirectUriKey = 'pending_redirect_uri';
  static const _pendingCodeVerifierKey = 'pending_code_verifier';
  static const _pendingStateKey = 'pending_state';
  static const _pendingScopeKey = 'pending_scope';
  static const _pendingCreatedAtKey = 'pending_created_at';
  static const _azureOpenAiEndpointKey = 'azure_openai_endpoint';
  static const _azureOpenAiKeyKey = 'azure_openai_key';
  static const _ttsLanguageKey = 'tts_language';
  static const _ttsSpeedKey = 'tts_speed';

  final FlutterSecureStorage? _injectedStorage;
  final OhosSecureStorageBridge _ohosStorage;

  const AuthStorage({
    FlutterSecureStorage? secureStorage,
    OhosSecureStorageBridge ohosStorage = const OhosSecureStorageBridge(),
  }) : _injectedStorage = secureStorage,
       _ohosStorage = ohosStorage;

  bool get _useOhosDirect => _injectedStorage == null && OhosPlatform.isOhos;

  FlutterSecureStorage get _secureStorage =>
      _injectedStorage ?? const FlutterSecureStorage();

  Future<String?> _read(String key) {
    if (_useOhosDirect) {
      return _ohosStorage.read(key: key);
    }
    return _secureStorage.read(key: key);
  }

  Future<void> _write(String key, String value) {
    if (_useOhosDirect) {
      return _ohosStorage.write(key: key, value: value);
    }
    return _secureStorage.write(key: key, value: value);
  }

  Future<void> _delete(String key) {
    if (_useOhosDirect) {
      return _ohosStorage.delete(key: key);
    }
    return _secureStorage.delete(key: key);
  }

  Future<AuthSession?> readSession() async {
    final baseUrl = await _read(_baseUrlKey);
    final accessToken = await _read(_accessTokenKey);

    if (baseUrl == null || accessToken == null) {
      return null;
    }

    final scope = await _read(_scopeKey) ?? '';
    return AuthSession(
      baseUrl: baseUrl,
      accessToken: accessToken,
      scope: scope,
    );
  }

  Future<void> writeSession(AuthSession session) async {
    await _write(_baseUrlKey, session.baseUrl);
    await _write(_accessTokenKey, session.accessToken);
    await _write(_scopeKey, session.scope);
  }

  Future<void> clearSession() async {
    await _delete(_baseUrlKey);
    await _delete(_accessTokenKey);
    await _delete(_scopeKey);
    await _delete('token');
  }

  Future<PendingOAuthFlow?> readPendingFlow() async {
    final baseUrl = await _read(_pendingBaseUrlKey);
    final clientId = await _read(_pendingClientIdKey);
    final redirectUri = await _read(_pendingRedirectUriKey);
    final codeVerifier = await _read(_pendingCodeVerifierKey);
    final state = await _read(_pendingStateKey);
    final scope = await _read(_pendingScopeKey);
    final createdAtRaw = await _read(_pendingCreatedAtKey);

    if (baseUrl == null ||
        clientId == null ||
        redirectUri == null ||
        codeVerifier == null ||
        state == null ||
        scope == null ||
        createdAtRaw == null) {
      return null;
    }

    final createdAtMillis = int.tryParse(createdAtRaw);
    if (createdAtMillis == null) {
      await clearPendingFlow();
      return null;
    }

    return PendingOAuthFlow(
      baseUrl: baseUrl,
      clientId: clientId,
      redirectUri: redirectUri,
      codeVerifier: codeVerifier,
      state: state,
      scope: scope,
      createdAt: DateTime.fromMillisecondsSinceEpoch(createdAtMillis),
    );
  }

  Future<void> writePendingFlow(PendingOAuthFlow flow) async {
    await _write(_pendingBaseUrlKey, flow.baseUrl);
    await _write(_pendingClientIdKey, flow.clientId);
    await _write(_pendingRedirectUriKey, flow.redirectUri);
    await _write(_pendingCodeVerifierKey, flow.codeVerifier);
    await _write(_pendingStateKey, flow.state);
    await _write(_pendingScopeKey, flow.scope);
    await _write(
      _pendingCreatedAtKey,
      flow.createdAt.millisecondsSinceEpoch.toString(),
    );
  }

  Future<void> clearPendingFlow() async {
    await _delete(_pendingBaseUrlKey);
    await _delete(_pendingClientIdKey);
    await _delete(_pendingRedirectUriKey);
    await _delete(_pendingCodeVerifierKey);
    await _delete(_pendingStateKey);
    await _delete(_pendingScopeKey);
    await _delete(_pendingCreatedAtKey);
  }

  Future<String?> readAzureOpenAiEndpoint() async {
    return _read(_azureOpenAiEndpointKey);
  }

  Future<String?> readAzureOpenAiKey() async {
    return _read(_azureOpenAiKeyKey);
  }

  Future<void> writeAzureOpenAiSettings({
    required String endpoint,
    required String apiKey,
  }) async {
    await _write(_azureOpenAiEndpointKey, endpoint);
    await _write(_azureOpenAiKeyKey, apiKey);
  }

  Future<void> clearAzureOpenAiSettings() async {
    await _delete(_azureOpenAiEndpointKey);
    await _delete(_azureOpenAiKeyKey);
  }

  Future<String?> readTtsLanguage() async {
    return _read(_ttsLanguageKey);
  }

  Future<void> writeTtsLanguage(String languageCode) async {
    await _write(_ttsLanguageKey, languageCode);
  }

  Future<double?> readTtsSpeed() async {
    final raw = await _read(_ttsSpeedKey);
    if (raw == null) return null;
    return double.tryParse(raw);
  }

  Future<void> writeTtsSpeed(double speed) async {
    await _write(_ttsSpeedKey, speed.toString());
  }
}
