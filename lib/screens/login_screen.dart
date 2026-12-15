// SPDX-License-Identifier: GPL-3.0-or-later

import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../l10n/app_strings.dart';
import '../models/auth_session.dart';
import '../services/auth_service.dart';
import '../services/oauth_service.dart';

enum _LoginMode { oauth, token }

class LoginScreen extends StatefulWidget {
  final AuthService authService;
  final ValueChanged<AuthSession> onAuthenticated;

  const LoginScreen({
    super.key,
    required this.authService,
    required this.onAuthenticated,
  });

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _urlController = TextEditingController();
  final _tokenController = TextEditingController();
  final _appLinks = AppLinks();

  StreamSubscription<Uri>? _linkSubscription;
  _LoginMode _mode = _LoginMode.oauth;
  bool _loading = false;
  bool _awaitingRedirect = false;
  bool _handlingRedirect = false;
  bool _obscureToken = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _initializeDeepLinks();
  }

  @override
  void dispose() {
    _urlController.dispose();
    _tokenController.dispose();
    _linkSubscription?.cancel();
    super.dispose();
  }

  Future<void> _initializeDeepLinks() async {
    try {
      _linkSubscription = _appLinks.uriLinkStream.listen(
        (uri) => unawaited(_handleRedirectUri(uri)),
        onError: (_) {
          if (!mounted) return;
          setState(() {
            _awaitingRedirect = false;
            _loading = false;
            _error = AppStrings.of(context).t(
              '无法读取 OAuth 回调，请重新发起登录。',
              'Could not read the OAuth callback. Start again.',
            );
          });
        },
      );

      final initialUri = await _appLinks.getInitialLink();
      if (initialUri != null) {
        await _handleRedirectUri(initialUri);
      }
    } catch (_) {
      // Ignore if platform link channel is unavailable in host tests.
    }
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    if (_mode == _LoginMode.token) {
      await _loginWithToken();
    } else {
      await _loginWithOAuth();
    }
  }

  Future<void> _loginWithToken() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final session = await widget.authService.signInWithToken(
        rawBaseUrl: _urlController.text,
        rawToken: _tokenController.text,
      );
      if (!mounted) return;
      widget.onAuthenticated(session);
    } on AuthException catch (error) {
      if (!mounted) return;
      setState(() => _error = error.message);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = AppStrings.of(context).t(
          '无法连接到服务器，请检查地址与网络。',
          'Could not connect to server. Check the URL and network.',
        );
      });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loginWithOAuth() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    final url = AuthService.normalizeBaseUrl(_urlController.text);

    try {
      final pendingFlow = await widget.authService.startAuthorization(url);
      final authorizationUri = widget.authService.buildAuthorizationUri(
        pendingFlow,
      );

      final launched = await launchUrl(
        authorizationUri,
        mode: LaunchMode.externalApplication,
      );
      if (!launched) {
        await widget.authService.cancelPendingAuthorization();
        throw const AuthException(
          'Could not open the browser to continue the OAuth sign-in.',
        );
      }

      if (!mounted) return;
      setState(() {
        _awaitingRedirect = true;
        _loading = false;
      });
    } on AuthException catch (error) {
      if (!mounted) return;
      setState(() {
        _awaitingRedirect = false;
        _error = error.message;
      });
    } on OAuthServiceException catch (error) {
      if (!mounted) return;
      setState(() {
        _awaitingRedirect = false;
        _error = error.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _awaitingRedirect = false;
        _error = AppStrings.of(context).t(
          '无法发起 OAuth 登录，请检查服务器地址或改用 API 令牌登录。',
          'Could not start OAuth sign-in. Check the URL or use API Token.',
        );
      });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _handleRedirectUri(Uri uri) async {
    if (!widget.authService.isRedirectUri(uri) || _handlingRedirect) {
      return;
    }

    setState(() {
      _handlingRedirect = true;
      _loading = true;
      _error = null;
    });

    try {
      final session = await widget.authService.completeAuthorization(uri);
      if (!mounted) return;
      widget.onAuthenticated(session);
    } on OAuthServiceException catch (error) {
      if (!mounted) return;
      setState(() => _error = error.message);
    } on AuthException catch (error) {
      if (!mounted) return;
      setState(() => _error = error.message);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = AppStrings.of(context).t(
          '完成 OAuth 登录失败，请重试。',
          'Could not complete the OAuth sign-in. Start again.',
        );
      });
    } finally {
      if (mounted) {
        setState(() {
          _handlingRedirect = false;
          _awaitingRedirect = false;
          _loading = false;
        });
      }
    }
  }

  Future<void> _cancelPendingLogin() async {
    await widget.authService.cancelPendingAuthorization();
    if (!mounted) return;
    setState(() {
      _awaitingRedirect = false;
      _loading = false;
      _error = null;
    });
  }

  bool get _isInsecureUrl =>
      _urlController.text.trim().toLowerCase().startsWith('http://');

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final theme = Theme.of(context);

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Form(
                key: _formKey,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Icon(
                      Icons.menu_book_rounded,
                      size: 64,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(height: 16),
                    Text(
                      s.appTitle,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.headlineMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      s.connectInstance,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 24),
                    SegmentedButton<_LoginMode>(
                      segments: [
                        ButtonSegment(
                          value: _LoginMode.oauth,
                          icon: const Icon(Icons.lock_open_rounded),
                          label: Text(s.oauthMode),
                        ),
                        ButtonSegment(
                          value: _LoginMode.token,
                          icon: const Icon(Icons.vpn_key_outlined),
                          label: Text(s.tokenMode),
                        ),
                      ],
                      selected: {_mode},
                      onSelectionChanged: (selection) {
                        setState(() {
                          _mode = selection.first;
                          _error = null;
                        });
                      },
                    ),
                    const SizedBox(height: 20),
                    TextFormField(
                      controller: _urlController,
                      decoration: InputDecoration(
                        labelText: s.serverUrl,
                        hintText: s.serverUrlHint,
                        prefixIcon: const Icon(Icons.link),
                        border: const OutlineInputBorder(),
                      ),
                      keyboardType: TextInputType.url,
                      autocorrect: false,
                      onChanged: (_) => setState(() {}),
                      validator: (value) {
                        if (value == null || value.trim().isEmpty) {
                          return s.enterServerUrl;
                        }
                        final uri = Uri.tryParse(value.trim());
                        if (uri == null ||
                            !uri.hasScheme ||
                            !uri.hasAuthority ||
                            (uri.scheme != 'https' && uri.scheme != 'http')) {
                          return s.enterValidUrl;
                        }
                        return null;
                      },
                    ),
                    if (_isInsecureUrl) ...[
                      const SizedBox(height: 12),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            Icons.warning_amber_rounded,
                            size: 18,
                            color: theme.colorScheme.error,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              s.insecureHttpWarning,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.error,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                    if (_mode == _LoginMode.token) ...[
                      const SizedBox(height: 16),
                      TextFormField(
                        controller: _tokenController,
                        obscureText: _obscureToken,
                        autocorrect: false,
                        decoration: InputDecoration(
                          labelText: s.apiToken,
                          hintText: s.apiTokenHint,
                          prefixIcon: const Icon(Icons.key_outlined),
                          border: const OutlineInputBorder(),
                          suffixIcon: IconButton(
                            onPressed: () =>
                                setState(() => _obscureToken = !_obscureToken),
                            icon: Icon(
                              _obscureToken
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                            ),
                          ),
                        ),
                        validator: (value) {
                          if (_mode != _LoginMode.token) return null;
                          if (value == null || value.trim().isEmpty) {
                            return s.enterApiToken;
                          }
                          return null;
                        },
                      ),
                    ],
                    if (_awaitingRedirect) ...[
                      const SizedBox(height: 16),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.secondaryContainer,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          s.finishInBrowser,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSecondaryContainer,
                          ),
                        ),
                      ),
                    ],
                    if (_error != null) ...[
                      const SizedBox(height: 16),
                      Text(
                        _error!,
                        style: TextStyle(color: theme.colorScheme.error),
                      ),
                    ],
                    const SizedBox(height: 24),
                    FilledButton(
                      onPressed: _loading ? null : _submit,
                      child: _loading
                          ? const SizedBox(
                              height: 20,
                              width: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Text(
                              _mode == _LoginMode.oauth
                                  ? s.signInWithOAuth
                                  : s.signInWithToken,
                            ),
                    ),
                    if (_awaitingRedirect) ...[
                      const SizedBox(height: 12),
                      TextButton(
                        onPressed: _handlingRedirect
                            ? null
                            : _cancelPendingLogin,
                        child: Text(s.startOver),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
