// SPDX-License-Identifier: GPL-3.0-or-later

import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Platform helpers that compile cleanly on both standard Flutter and
/// Flutter for OpenHarmony without depending on fork-only enum constants.
class OhosPlatform {
  const OhosPlatform._();

  static bool get isOhos {
    if (kIsWeb) return false;
    return Platform.operatingSystem == 'ohos' ||
        defaultTargetPlatform.name == 'ohos';
  }
}

/// Bridges HarmonyOS ShareKit receive/send channels to Flutter.
class OhosShareBridge {
  static const MethodChannel _methodChannel = MethodChannel(
    'org.readeck.flutter/share',
  );
  static const EventChannel _eventChannel = EventChannel(
    'org.readeck.flutter/share_events',
  );

  OhosShareBridge._();

  static final OhosShareBridge instance = OhosShareBridge._();

  Stream<String>? _cachedStream;

  /// Stream of text/URLs shared to the app while running.
  Stream<String> get incomingShares {
    if (!OhosPlatform.isOhos) {
      return const Stream<String>.empty();
    }
    _cachedStream ??= _eventChannel
        .receiveBroadcastStream()
        .where((event) => event is String && event.trim().isNotEmpty)
        .cast<String>();
    return _cachedStream!;
  }

  /// Returns a shared text/URL received at cold-start (if any).
  Future<String?> getInitialSharedText() async {
    if (!OhosPlatform.isOhos) return null;
    try {
      final value = await _methodChannel.invokeMethod<String?>(
        'getInitialSharedText',
      );
      if (value == null || value.trim().isEmpty) return null;
      return value.trim();
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  /// Shares a URL and optional title via HarmonyOS System Share Sheet.
  /// Returns true if the native share sheet opened; falls back to copying
  /// the URL to clipboard on non-OHOS platforms.
  Future<bool> shareLink({required String url, String? title}) async {
    if (OhosPlatform.isOhos) {
      try {
        final result = await _methodChannel.invokeMethod<bool>('shareLink', {
          'url': url,
          'title': title ?? '',
        });
        if (result == true) return true;
      } on MissingPluginException {
        // Fall through to clipboard copy.
      } on PlatformException {
        // Fall through to clipboard copy.
      }
    }
    await Clipboard.setData(ClipboardData(text: url));
    return false;
  }

  /// Extracts the first HTTP(S) URL from arbitrary shared text.
  static String? extractFirstHttpUrl(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    final regex = RegExp(
      r'https?://[^\s<>"{}|\\^`\[\]]+',
      caseSensitive: false,
    );
    final match = regex.firstMatch(trimmed);
    if (match == null) return null;
    var url = match.group(0)!;
    // Strip trailing Chinese/ASCII punctuation commonly glued to shared links.
    while (url.isNotEmpty &&
        const [')', ']', '}', '.', ',', ';', '!', '?', '。', '，', '）', '】', '》']
            .contains(url[url.length - 1])) {
      url = url.substring(0, url.length - 1);
    }
    final parsed = Uri.tryParse(url);
    if (parsed == null || !parsed.hasScheme || !parsed.hasAuthority) {
      return null;
    }
    return url;
  }

  /// Extracts a human-readable title hint when shared text includes a title
  /// alongside a URL.
  static String? extractTitleHint(String raw, String extractedUrl) {
    final cleaned = raw.replaceFirst(extractedUrl, '').trim();
    if (cleaned.isEmpty) return null;
    final firstLine = cleaned
        .split(RegExp(r'[\r\n]+'))
        .map((line) => line.trim())
        .firstWhere((line) => line.isNotEmpty, orElse: () => '');
    if (firstLine.isEmpty || firstLine.length > 200) return null;
    return firstLine;
  }
}
