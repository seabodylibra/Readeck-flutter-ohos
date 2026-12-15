// SPDX-License-Identifier: GPL-3.0-or-later

import 'package:flutter/material.dart';

enum ReaderColorTheme { auto, paper, sepia, dark, amoled }

class ReadingPreferences {
  final ThemeMode themeMode;
  final String localeCode; // 'system' | 'zh' | 'en'
  final double readerFontSize;
  final double readerLineHeight;
  final ReaderColorTheme readerTheme;
  final bool aiSummaryEnabled;

  const ReadingPreferences({
    this.themeMode = ThemeMode.system,
    this.localeCode = 'system',
    this.readerFontSize = 17.0,
    this.readerLineHeight = 1.65,
    this.readerTheme = ReaderColorTheme.auto,
    this.aiSummaryEnabled = false,
  });

  Locale? get resolvedLocale {
    switch (localeCode) {
      case 'zh':
        return const Locale('zh', 'CN');
      case 'en':
        return const Locale('en', 'US');
      default:
        return null;
    }
  }

  ReadingPreferences copyWith({
    ThemeMode? themeMode,
    String? localeCode,
    double? readerFontSize,
    double? readerLineHeight,
    ReaderColorTheme? readerTheme,
    bool? aiSummaryEnabled,
  }) {
    return ReadingPreferences(
      themeMode: themeMode ?? this.themeMode,
      localeCode: localeCode ?? this.localeCode,
      readerFontSize: readerFontSize ?? this.readerFontSize,
      readerLineHeight: readerLineHeight ?? this.readerLineHeight,
      readerTheme: readerTheme ?? this.readerTheme,
      aiSummaryEnabled: aiSummaryEnabled ?? this.aiSummaryEnabled,
    );
  }

  Map<String, dynamic> toJson() => {
    'theme_mode': themeMode.name,
    'locale_code': localeCode,
    'reader_font_size': readerFontSize,
    'reader_line_height': readerLineHeight,
    'reader_theme': readerTheme.name,
    'ai_summary_enabled': aiSummaryEnabled,
  };

  factory ReadingPreferences.fromJson(Map<String, dynamic> json) {
    final themeName = json['theme_mode'] as String?;
    final themeMode = ThemeMode.values.firstWhere(
      (m) => m.name == themeName,
      orElse: () => ThemeMode.system,
    );
    final readerThemeName = json['reader_theme'] as String?;
    final readerTheme = ReaderColorTheme.values.firstWhere(
      (t) => t.name == readerThemeName,
      orElse: () => ReaderColorTheme.auto,
    );
    final fontSize = ((json['reader_font_size'] as num?)?.toDouble() ?? 17.0)
        .clamp(13.0, 26.0);
    final lineHeight =
        ((json['reader_line_height'] as num?)?.toDouble() ?? 1.65)
            .clamp(1.25, 2.2);
    final locale = json['locale_code'] as String? ?? 'system';
    return ReadingPreferences(
      themeMode: themeMode,
      localeCode: (locale == 'zh' || locale == 'en') ? locale : 'system',
      readerFontSize: fontSize,
      readerLineHeight: lineHeight,
      readerTheme: readerTheme,
      // Explicitly defaults to false unless user opted in.
      aiSummaryEnabled: json['ai_summary_enabled'] == true,
    );
  }
}
