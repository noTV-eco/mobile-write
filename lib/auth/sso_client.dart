// SSO sign-in shared with the other noemt apps (same flow as mobile-music):
// email/password (+ 2FA) at the account service, the noemt_sso cookie is kept
// in secure storage and sent to the Write server.
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

const String kWriteOrigin = 'https://write.noemt.dev';
const String kAccountOrigin = 'https://account.noemt.dev';


abstract class CookieStore {
  Future<String?> read();
  Future<void> write(String value);
  Future<void> clear();
}

class SecureCookieStore implements CookieStore {
  SecureCookieStore([FlutterSecureStorage? storage])
    : _storage = storage ?? const FlutterSecureStorage();

  static const _key = 'noemt_sso_cookie';
  final FlutterSecureStorage _storage;

  @override
  Future<String?> read() => _storage.read(key: _key);

  @override
  Future<void> write(String value) => _storage.write(key: _key, value: value);

  @override
  Future<void> clear() => _storage.delete(key: _key);
}

class MemoryCookieStore implements CookieStore {
  String? _val;
  @override
  Future<String?> read() async => _val;
  @override
  Future<void> write(String value) async => _val = value;
  @override
  Future<void> clear() async => _val = null;
}

class SessionInfo {
  const SessionInfo({
    required this.authenticated,
    this.email,
    this.displayName,
    this.language,
    this.userKey,
    this.isAdmin = false,
  });

  final bool authenticated;
  final String? email;
  final String? displayName;
  final String? language;
  final String? userKey;
  final bool isAdmin;
}

sealed class LoginResult {
  const LoginResult();
}

class LoginSuccess extends LoginResult {
  const LoginSuccess(this.session);
  final SessionInfo session;
}

class LoginNeeds2fa extends LoginResult {
  const LoginNeeds2fa();
}

class LoginError extends LoginResult {
  const LoginError(this.message);
  final String message;
}

class SsoClient {
  SsoClient({http.Client? httpClient, CookieStore? store, this.origin = kWriteOrigin, this.accountOrigin = kAccountOrigin})
    : _http = httpClient ?? http.Client(),
      _store = store ?? SecureCookieStore();

  final String origin;
  final String accountOrigin;
  final http.Client _http;
  final CookieStore _store;
  String? _cookie;
  String? _pending2faCookie;

  String? get cookie => _cookie;
  String? get pending2faCookie => _pending2faCookie;

  Future<String?> loadCookie() async {
    _cookie = await _store.read();
    return _cookie;
  }

  Map<String, String> authHeaders([Map<String, String>? extra]) {
    final h = <String, String>{'Origin': origin, ...?extra};
    if (_cookie != null && _cookie!.isNotEmpty) {
      h['Cookie'] = 'noemt_sso=$_cookie';
      h['X-SSO-Cookie'] = _cookie!;
    }
    return h;
  }

  static String? extractCookie(String rawSetCookie, String name) {
    final pattern = RegExp('(?:^|,\\s*)${RegExp.escape(name)}=([^;,\\s]+)');
    final matches = pattern.allMatches(rawSetCookie).toList();
    if (matches.isEmpty) return null;
    return matches.last.group(1);
  }

  void _captureCookies(http.BaseResponse resp) {
    final raw = resp.headers['set-cookie'];
    if (raw == null || raw.isEmpty) return;
    final sso = extractCookie(raw, 'noemt_sso');
    if (sso != null && sso.isNotEmpty) {
      _cookie = sso;
    }
    final pending2fa = extractCookie(raw, 'noemt_2fa_pending');
    if (pending2fa != null && pending2fa.isNotEmpty) {
      _pending2faCookie = pending2fa;
    }
  }

  Future<void> _persistCookie() async {
    if (_cookie != null && _cookie!.isNotEmpty) {
      await _store.write(_cookie!);
    }
  }

  void cancel2fa() {
    _pending2faCookie = null;
  }

  Future<SessionInfo> checkSession() async {
    await loadCookie();
    if (_cookie == null || _cookie!.isEmpty) {
      return const SessionInfo(authenticated: false);
    }
    final r = await _http.get(
      Uri.parse('$origin/api/session'),
      headers: authHeaders(),
    );
    if (r.statusCode != 200) return const SessionInfo(authenticated: false);
    final d = jsonDecode(r.body) as Map<String, dynamic>;
    return SessionInfo(
      authenticated: d['authenticated'] == true,
      email: (d['email'] ?? d['user'])?.toString(),
      displayName: d['displayName']?.toString(),
      language: d['language']?.toString(),
      userKey: d['userKey']?.toString(),
      isAdmin: d['isAdmin'] == true,
    );
  }

  Future<LoginResult> login(String email, String password) async {
    _pending2faCookie = null;
    final r = await _http.post(
      Uri.parse('$accountOrigin/sso/login'),
      headers: {
        'Content-Type': 'application/json',
        'Accept': 'application/json',
      },
      body: jsonEncode({'email': email.trim(), 'password': password}),
    );
    _captureCookies(r);
    await _persistCookie();
    Map<String, dynamic> body = {};
    try {
      body = jsonDecode(r.body) as Map<String, dynamic>;
    } catch (_) {}
    if (r.statusCode >= 400) {
      return LoginError(
        (body['error'] ?? 'Sign in failed (${r.statusCode})').toString(),
      );
    }
    if (body['requires2fa'] == true) {
      return const LoginNeeds2fa();
    }
    final session = await checkSession();
    return session.authenticated
        ? LoginSuccess(session)
        : LoginError(
            (body['error'] ?? 'No session cookie returned').toString(),
          );
  }

  Future<LoginResult> verify2fa(String code) async {
    final cookieParts = <String>[];
    if (_pending2faCookie != null && _pending2faCookie!.isNotEmpty) {
      cookieParts.add('noemt_2fa_pending=$_pending2faCookie');
    }
    if (_cookie != null && _cookie!.isNotEmpty) {
      cookieParts.add('noemt_sso=$_cookie');
    }
    final headers = <String, String>{
      'Content-Type': 'application/x-www-form-urlencoded',
    };
    if (cookieParts.isNotEmpty) {
      headers['Cookie'] = cookieParts.join('; ');
    }
    final req = http.Request('POST', Uri.parse('$accountOrigin/sso/2fa'))
      ..followRedirects = false
      ..headers.addAll(headers)
      ..bodyFields = {'code': code.trim()};
    final streamed = await _http.send(req);
    final resp = await http.Response.fromStream(streamed);
    _captureCookies(resp);
    await _persistCookie();
    final loc = resp.headers['location'] ?? '';
    if (loc.contains('error=')) {
      final rawErr = loc.split('error=').last.split('&').first;
      return LoginError(Uri.decodeQueryComponent(rawErr));
    }
    if (resp.statusCode >= 400) {
      return LoginError('2FA verification failed (${resp.statusCode})');
    }
    final session = await checkSession();
    if (session.authenticated) {
      _pending2faCookie = null;
      return LoginSuccess(session);
    }
    return const LoginError('2FA verification failed');
  }

  Future<LoginResult> loginWithCookie(String value) async {
    var trimmed = value.trim();
    if (trimmed.startsWith('noemt_sso=')) {
      trimmed = trimmed.substring('noemt_sso='.length).split(';').first.trim();
    }
    if (trimmed.isEmpty) {
      return const LoginError('Invalid or expired session cookie');
    }
    _cookie = trimmed;
    await _persistCookie();
    final session = await checkSession();
    if (session.authenticated) return LoginSuccess(session);
    await clearLocalSession();
    return const LoginError('Invalid or expired session cookie');
  }

  Future<void> clearLocalSession() async {
    _cookie = null;
    _pending2faCookie = null;
    await _store.clear();
  }

  Future<void> logout() async {
    if (_cookie != null && _cookie!.isNotEmpty) {
      try {
        await _http.post(
          Uri.parse('$accountOrigin/sso/logout'),
          headers: authHeaders({'Content-Type': 'application/json'}),
          body: '{}',
        );
      } catch (_) {}
    }
    await clearLocalSession();
  }
}
