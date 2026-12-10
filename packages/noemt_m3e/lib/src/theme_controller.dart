// Keeps the app's theme equal to the account theme on every device:
//   1. paints the last known theme at once (SharedPreferences cache, no flash on start),
//   2. GET https://account.noemt.dev/sso/theme with the app's SSO cookie,
//   3. stays subscribed to the account events socket (wss://account.noemt.dev/sso/events) and applies
//      {type:"theme"} pushes and the hello snapshot, reconnecting with backoff; language pushes are forwarded,
//   4. PUT /sso/theme when the user changes it here (last writer wins by updatedAt; a 409 adopts the server's).
// Without a stored account theme the app shows Android's wallpaper colours (dynamic colour) or its own accent.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'account_theme.dart';

const String kAccountOrigin = 'https://account.noemt.dev';

/// Returns the session headers (Cookie and/or X-SSO-Cookie) for the signed-in user, or null when signed out.
/// The controller always sends the account origin itself (/sso/theme refuses user-content hosts like media).
typedef SessionHeaders = FutureOr<Map<String, String>?> Function();

/// Session headers from the raw `noemt_sso` cookie value (null when signed out), for [AccountThemeController.headers].
Map<String, String>? ssoCookieHeaders(String? cookie) {
  if (cookie == null || cookie.isEmpty) return null;
  return {'Cookie': 'noemt_sso=$cookie', 'X-SSO-Cookie': cookie};
}

/// Storage seam for tests.
abstract class ThemeCache {
  Future<String?> read();
  Future<void> write(String value);
}

class PrefsThemeCache implements ThemeCache {
  const PrefsThemeCache([this.key = 'noemt_account_theme_v1']);
  final String key;
  @override
  Future<String?> read() async => (await SharedPreferences.getInstance()).getString(key);
  @override
  Future<void> write(String value) async => (await SharedPreferences.getInstance()).setString(key, value);
}

class MemoryThemeCache implements ThemeCache {
  String? value;
  @override
  Future<String?> read() async => value;
  @override
  Future<void> write(String v) async => value = v;
}

class AccountThemeController extends ChangeNotifier with WidgetsBindingObserver {
  AccountThemeController({
    required this.headers,
    this.fallbackSeed,
    this.origin = kAccountOrigin,
    http.Client? httpClient,
    ThemeCache? cache,
    this.useDynamicColor = true,
    this.onLanguage,
    this.onSignedOut,
  }) : _http = httpClient ?? http.Client(),
       _cache = cache ?? const PrefsThemeCache();

  final SessionHeaders headers;

  /// App accent used when neither the account nor the platform offers a colour.
  final Color? fallbackSeed;
  final String origin;
  final bool useDynamicColor;

  /// Account language changed on another device ("de" / "en").
  final void Function(String language)? onLanguage;

  /// The events socket reported that this session was revoked (signed out elsewhere).
  final VoidCallback? onSignedOut;

  final http.Client _http;
  final ThemeCache _cache;

  AccountTheme? _account;
  Color? _platformSeed;
  bool _started = false;
  bool _disposed = false;
  WebSocket? _ws;
  Timer? _retry;
  int _attempt = 0;
  String? _since;

  /// The stored account theme, or null when the account never chose one.
  AccountTheme? get account => _account;

  /// What the app renders with right now.
  AccountTheme get effective {
    final a = _account;
    if (a != null && a.updatedAt > 0) return a;
    final seed = _platformSeed ?? fallbackSeed;
    return seed == null ? (a ?? AccountTheme.fallback) : (a ?? AccountTheme.fallback).copyWith(seed: seed);
  }

  ThemeMode get themeMode => effective.themeMode;

  /// Load the cache and platform colour; call once before runApp or in initState.
  Future<void> start() async {
    if (_started) return;
    _started = true;
    WidgetsBinding.instance.addObserver(this);
    try {
      final raw = await _cache.read();
      if (raw != null) _account = AccountTheme.fromJson(jsonDecode(raw));
    } catch (_) {}
    if (useDynamicColor && !kIsWeb && Platform.isAndroid) {
      try {
        final palette = await DynamicColorPlugin.getCorePalette();
        if (palette != null) _platformSeed = Color(palette.primary.get(40));
      } catch (_) {}
    }
    _notify();
  }

  /// Signed in (or app resumed): fetch and subscribe.
  Future<void> connect() async {
    await refresh();
    _openSocket();
  }

  /// Signed out: stop listening, keep the cached look (the sign-in screen keeps the colours).
  void disconnect() {
    _retry?.cancel();
    _retry = null;
    _ws?.close();
    _ws = null;
  }

  Future<void> refresh() async {
    final h = await headers();
    if (h == null) return;
    try {
      final r = await _http
          .get(Uri.parse('$origin/sso/theme'), headers: {...h, 'Origin': origin, 'Accept': 'application/json'})
          .timeout(const Duration(seconds: 10));
      if (r.statusCode != 200) return;
      final body = jsonDecode(r.body);
      if (body is Map) _adopt(AccountTheme.fromJson(body['theme']));
    } catch (_) {
      // Offline: keep the cached theme.
    }
  }

  /// Change the account theme from this device (optimistic; reverted to the server's on conflict).
  Future<bool> update(AccountTheme next) async {
    final stamped = next.copyWith(updatedAt: math.max(DateTime.now().millisecondsSinceEpoch, (_account?.updatedAt ?? 0) + 1));
    _account = stamped;
    unawaited(_save());
    _notify();
    final h = await headers();
    if (h == null) return false;
    try {
      final r = await _http
          .put(
            Uri.parse('$origin/sso/theme'),
            headers: {
              ...h,
              'Origin': origin,
              'Content-Type': 'application/json',
              'Accept': 'application/json',
            },
            body: jsonEncode(stamped.toJson()),
          )
          .timeout(const Duration(seconds: 10));
      if (r.statusCode == 200 || r.statusCode == 409) {
        final body = jsonDecode(r.body);
        if (body is Map) _adopt(AccountTheme.fromJson(body['theme']), force: true);
        return r.statusCode == 200;
      }
    } catch (_) {}
    return false;
  }

  void _adopt(AccountTheme? t, {bool force = false}) {
    if (t == null) return;
    if (!force && _account != null && t.updatedAt < _account!.updatedAt) return;
    if (t == _account) return;
    _account = t;
    unawaited(_save());
    _notify();
  }

  Future<void> _save() async {
    final a = _account;
    if (a == null) return;
    try {
      await _cache.write(jsonEncode(a.toJson()));
    } catch (_) {}
  }

  /// Handle one account-events message (public for tests).
  @visibleForTesting
  void handleEvent(Object? msg) {
    if (msg is! Map) return;
    final epoch = msg['epoch'];
    final seq = msg['seq'];
    if (epoch is String && seq is num) _since = '$epoch:${seq.toInt()}';
    switch (msg['type']) {
      case 'hello':
        final snap = msg['snapshot'];
        if (snap is Map) {
          _adopt(AccountTheme.fromJson(snap['theme']));
          final lang = snap['language'];
          if (lang is String) onLanguage?.call(lang);
        }
        final events = msg['events'];
        if (events is List) events.forEach(handleEvent);
      case 'theme':
        final p = msg['payload'];
        if (p is Map) _adopt(AccountTheme.fromJson(p['theme']));
      case 'language':
        final p = msg['payload'];
        if (p is Map && p['language'] is String) onLanguage?.call(p['language'] as String);
      case 'session':
        final p = msg['payload'];
        if (p is Map && (p['state'] == 'revoked' || p['state'] == 'unauthenticated')) {
          disconnect();
          onSignedOut?.call();
        }
    }
  }

  Future<void> _openSocket() async {
    if (_disposed || _ws != null) return;
    final h = await headers();
    if (h == null) return;
    _retry?.cancel();
    try {
      final wsOrigin = origin.replaceFirst('https://', 'wss://').replaceFirst('http://', 'ws://');
      final q = _since == null ? '' : '?since=${Uri.encodeQueryComponent(_since!)}';
      final ws = await WebSocket.connect('$wsOrigin/sso/events$q', headers: {...h, 'Origin': origin}).timeout(const Duration(seconds: 10));
      if (_disposed) {
        unawaited(ws.close());
        return;
      }
      _ws = ws;
      _attempt = 0;
      ws.pingInterval = const Duration(seconds: 25);
      ws.listen(
        (data) {
          try {
            handleEvent(jsonDecode(data is String ? data : utf8.decode(data as List<int>)));
          } catch (_) {}
        },
        onDone: () {
          final code = ws.closeCode;
          if (identical(_ws, ws)) _ws = null;
          if (code == 4401) return; // signed out: handled via the session message
          _scheduleRetry();
        },
        onError: (_) {},
        cancelOnError: true,
      );
    } catch (_) {
      _ws = null;
      _scheduleRetry();
    }
  }

  void _scheduleRetry() {
    if (_disposed) return;
    _retry?.cancel();
    final secs = math.min(60, 1 << math.min(_attempt, 6));
    _attempt++;
    _retry = Timer(Duration(seconds: secs), _openSocket);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // Back from background: catch up (the socket may have died while suspended).
      unawaited(refresh());
      if (_ws == null) {
        _attempt = 0;
        unawaited(_openSocket());
      }
    } else if (state == AppLifecycleState.paused) {
      // Do not hold a socket open in the background (battery); resume reconnects with ?since.
      disconnect();
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    disconnect();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}
