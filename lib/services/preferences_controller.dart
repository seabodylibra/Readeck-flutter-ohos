// SPDX-License-Identifier: GPL-3.0-or-later

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../models/reading_preferences.dart';

/// Manages non-sensitive UI/reading preferences persisted locally as JSON.
/// Sensitive secrets (OAuth tokens, API keys) remain strictly in AuthStorage.
class PreferencesController extends ChangeNotifier {
  ReadingPreferences _prefs = const ReadingPreferences();
  bool _loaded = false;

  ReadingPreferences get value => _prefs;
  bool get isLoaded => _loaded;

  Future<File> _prefsFile() async {
    final dir = await getApplicationSupportDirectory();
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }
    return File('${dir.path}/reading_prefs.json');
  }

  Future<void> load() async {
    try {
      final file = await _prefsFile();
      if (file.existsSync()) {
        final raw = await file.readAsString();
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) {
          _prefs = ReadingPreferences.fromJson(decoded);
        }
      }
    } catch (_) {
      _prefs = const ReadingPreferences();
    } finally {
      _loaded = true;
      notifyListeners();
    }
  }

  Future<void> update(ReadingPreferences next) async {
    _prefs = next;
    notifyListeners();
    try {
      final file = await _prefsFile();
      final tmp = File('${file.path}.tmp');
      await tmp.writeAsString(jsonEncode(next.toJson()));
      await tmp.rename(file.path);
    } catch (_) {
      // Keep in-memory state even if disk write fails in restricted test env.
    }
  }
}
