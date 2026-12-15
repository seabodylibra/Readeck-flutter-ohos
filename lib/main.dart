// SPDX-License-Identifier: GPL-3.0-or-later

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'l10n/app_strings.dart';
import 'models/auth_session.dart';
import 'screens/bookmarks_screen.dart';
import 'screens/login_screen.dart';
import 'services/auth_service.dart';
import 'services/preferences_controller.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  final preferencesController = PreferencesController();
  await preferencesController.load();
  runApp(
    ReadeckApp(
      authService: AuthService(),
      preferencesController: preferencesController,
    ),
  );
}

class ReadeckApp extends StatefulWidget {
  final AuthService authService;
  final PreferencesController? preferencesController;

  const ReadeckApp({
    super.key,
    required this.authService,
    this.preferencesController,
  });

  @override
  State<ReadeckApp> createState() => _ReadeckAppState();
}

class _ReadeckAppState extends State<ReadeckApp> {
  late final PreferencesController _prefsController;
  late final bool _ownsPrefsController;
  AuthSession? _session;
  bool _loading = true;
  String? _bootstrapError;

  @override
  void initState() {
    super.initState();
    if (widget.preferencesController != null) {
      _prefsController = widget.preferencesController!;
      _ownsPrefsController = false;
    } else {
      _prefsController = PreferencesController();
      _ownsPrefsController = true;
      _prefsController.load();
    }
    _restoreSession();
  }

  @override
  void dispose() {
    if (_ownsPrefsController) {
      _prefsController.dispose();
    }
    super.dispose();
  }

  Future<void> _restoreSession() async {
    setState(() {
      _loading = true;
      _bootstrapError = null;
    });

    try {
      final session = await widget.authService.restoreSession();
      if (!mounted) return;
      setState(() => _session = session);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _session = null;
        _bootstrapError = error.toString();
      });
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  void _handleAuthenticated(AuthSession session) {
    setState(() => _session = session);
  }

  Future<void> _handleSignedOut() async {
    await widget.authService.signOut(session: _session);
    if (!mounted) return;
    setState(() => _session = null);
  }

  Future<void> _handleSessionExpired() async {
    await widget.authService.clearSession();
    if (!mounted) return;
    setState(() => _session = null);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _prefsController,
      builder: (context, _) {
        final prefs = _prefsController.value;
        return MaterialApp(
          title: 'Readeck',
          debugShowCheckedModeBanner: false,
          themeMode: prefs.themeMode,
          locale: prefs.resolvedLocale,
          supportedLocales: const [
            Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hans', countryCode: 'CN'),
            Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hans'),
            Locale('zh', 'CN'),
            Locale('zh'),
            Locale('en', 'US'),
            Locale('en'),
          ],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          theme: ThemeData(
            colorSchemeSeed: const Color(0xFF064C5C),
            brightness: Brightness.light,
            useMaterial3: true,
          ),
          darkTheme: ThemeData(
            colorSchemeSeed: const Color(0xFF064C5C),
            brightness: Brightness.dark,
            useMaterial3: true,
          ),
          home: Builder(
            builder: (context) {
              final isDark = Theme.of(context).brightness == Brightness.dark;
              return AnnotatedRegion<SystemUiOverlayStyle>(
                value: SystemUiOverlayStyle(
                  statusBarColor: Colors.transparent,
                  statusBarIconBrightness:
                      isDark ? Brightness.light : Brightness.dark,
                  statusBarBrightness:
                      isDark ? Brightness.dark : Brightness.light,
                  systemNavigationBarColor: Colors.transparent,
                  systemNavigationBarDividerColor: Colors.transparent,
                  systemNavigationBarIconBrightness:
                      isDark ? Brightness.light : Brightness.dark,
                  systemNavigationBarContrastEnforced: false,
                ),
                child: _buildHome(context),
              );
            },
          ),
        );
      },
    );
  }

  Widget _buildHome(BuildContext context) {
    final s = AppStrings.of(context);
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    if (_bootstrapError != null) {
      return Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(s.restoreLoginFailed, textAlign: TextAlign.center),
                const SizedBox(height: 8),
                Text(
                  _bootstrapError!,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    FilledButton.tonal(
                      onPressed: _restoreSession,
                      child: Text(s.retry),
                    ),
                    FilledButton(
                      onPressed: () {
                        setState(() {
                          _bootstrapError = null;
                          _session = null;
                        });
                      },
                      child: Text(s.t('前往登录', 'Sign in')),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    }

    if (_session == null) {
      return LoginScreen(
        authService: widget.authService,
        onAuthenticated: _handleAuthenticated,
      );
    }

    return BookmarksScreen(
      session: _session!,
      preferencesController: _prefsController,
      onSignedOut: _handleSignedOut,
      onSessionExpired: _handleSessionExpired,
    );
  }
}
