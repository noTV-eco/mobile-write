// noemt account sign-in (SSO, same flow as the sibling apps): email + password,
// TOTP second factor, or pasting an existing noemt_sso session cookie.
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../app_services.dart';
import '../auth/sso_client.dart';
import '../l10n/app_strings.dart';
import '../l10n/l10n.dart';
import '../theme.dart';
import 'brand.dart';
import 'paper.dart';
import 'state_views.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _totp = TextEditingController();
  final _cookie = TextEditingController();
  final _passwordFocus = FocusNode();
  final _totpFocus = FocusNode();
  bool _needs2fa = false, _showCookie = false, _obscure = true, _busy = false;
  String? _error;

  AppStrings get s => context.s;

  @override
  void dispose() {
    for (final c in [_email, _password, _totp, _cookie]) {
      c.dispose();
    }
    _passwordFocus.dispose();
    _totpFocus.dispose();
    super.dispose();
  }

  void _fail(String message) {
    HapticFeedback.mediumImpact();
    setState(() => _error = message);
  }

  void _done(SessionInfo session) {
    TextInput.finishAutofillContext();
    context.services.account.setSession(session);
    showMessage(context, s.tr('signed_in'));
    Navigator.of(context).pop();
  }

  Future<void> _run(Future<LoginResult> Function() call, String errorKey) async {
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final res = await call();
      if (!mounted) return;
      switch (res) {
        case LoginSuccess(:final session):
          _done(session);
        case LoginNeeds2fa():
          setState(() {
            _needs2fa = true;
            _totp.clear();
          });
          WidgetsBinding.instance.addPostFrameCallback((_) => _totpFocus.requestFocus());
        case LoginError():
          _fail(s.tr(errorKey));
      }
    } catch (e) {
      if (mounted) _fail(friendlyError(s, e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _submit() async {
    if (_busy) return;
    final sso = context.services.sso;
    if (_needs2fa) {
      if (_totp.text.trim().isEmpty) return _fail(s.tr('code_required'));
      return _run(() => sso.verify2fa(_totp.text), 'twofa_failed');
    }
    if (_email.text.trim().isEmpty || _password.text.isEmpty) return _fail(s.tr('email_password_required'));
    return _run(() => sso.login(_email.text, _password.text), 'login_failed');
  }

  Future<void> _submitCookie() async {
    if (_busy) return;
    if (_cookie.text.trim().isEmpty) return _fail(s.tr('cookie_required'));
    final sso = context.services.sso;
    return _run(() => sso.loginWithCookie(_cookie.text), 'cookie_invalid');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final fields = <Widget>[
      if (_showCookie) ...[
        Text(s.tr('cookie_hint'), style: theme.textTheme.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
        const SizedBox(height: Space.md),
        TextField(
          controller: _cookie,
          enabled: !_busy,
          autocorrect: false,
          enableSuggestions: false,
          decoration: InputDecoration(labelText: s.tr('session_cookie'), prefixIcon: const Icon(Icons.cookie_outlined)),
          onSubmitted: (_) => _submitCookie(),
        ),
      ] else if (_needs2fa) ...[
        Text(s.tr('twofa_title'), style: theme.textTheme.titleMedium),
        const SizedBox(height: Space.xs),
        Text(s.tr('totp_hint'), style: theme.textTheme.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
        const SizedBox(height: Space.lg),
        TextField(
          controller: _totp,
          focusNode: _totpFocus,
          enabled: !_busy,
          keyboardType: TextInputType.visiblePassword,
          autocorrect: false,
          autofillHints: const [AutofillHints.oneTimeCode],
          style: theme.textTheme.titleLarge?.copyWith(letterSpacing: 4),
          decoration: InputDecoration(labelText: s.tr('totp_code'), prefixIcon: const Icon(Icons.pin_outlined)),
          onSubmitted: (_) => _submit(),
        ),
      ] else ...[
        TextField(
          key: const ValueKey('email'),
          controller: _email,
          enabled: !_busy,
          keyboardType: TextInputType.emailAddress,
          textInputAction: TextInputAction.next,
          autocorrect: false,
          autofillHints: const [AutofillHints.email, AutofillHints.username],
          decoration: InputDecoration(labelText: s.tr('email'), prefixIcon: const Icon(Icons.alternate_email_rounded)),
          onSubmitted: (_) => _passwordFocus.requestFocus(),
        ),
        const SizedBox(height: Space.md),
        TextField(
          key: const ValueKey('password'),
          controller: _password,
          focusNode: _passwordFocus,
          enabled: !_busy,
          obscureText: _obscure,
          textInputAction: TextInputAction.go,
          autocorrect: false,
          autofillHints: const [AutofillHints.password],
          decoration: InputDecoration(
            labelText: s.tr('password'),
            prefixIcon: const Icon(Icons.lock_outline_rounded),
            suffixIcon: IconButton(
              tooltip: s.tr(_obscure ? 'show_password' : 'hide_password'),
              icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined),
              onPressed: () => setState(() => _obscure = !_obscure),
            ),
          ),
          onSubmitted: (_) => _submit(),
        ),
      ],
    ];
    final wide = MediaQuery.sizeOf(context).width >= 840;
    final form = AutofillGroup(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (!wide) ...[
          const Center(child: BrandLogo(size: 68)),
          const SizedBox(height: Space.lg),
        ],
        Semantics(
          header: true,
          child: Text(s.tr('sign_in_title'), textAlign: wide ? TextAlign.start : TextAlign.center, style: theme.textTheme.headlineMedium),
        ),
        const SizedBox(height: Space.xs),
        Text(
          s.tr('sign_in_subtitle'),
          textAlign: wide ? TextAlign.start : TextAlign.center,
          style: theme.textTheme.bodyLarge?.copyWith(color: cs.onSurfaceVariant),
        ),
        const SizedBox(height: Space.xl),
        // The form sits on a sheet of paper.
        Container(
          padding: const EdgeInsets.fromLTRB(Space.lg + 4, Space.xl, Space.lg + 4, Space.lg + 4),
          decoration: BoxDecoration(
            color: cs.surface,
            borderRadius: BorderRadius.circular(Radii.xl),
            boxShadow: context.palette.lift(1),
          ),
          child: AnimatedSize(
            duration: Motion.medium,
            curve: Motion.curve,
            alignment: Alignment.topCenter,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              ...fields,
              AnimatedSwitcher(
                duration: Motion.fast,
                child: _error == null
                    ? const SizedBox(width: double.infinity)
                    : Padding(
                        key: ValueKey(_error),
                        padding: const EdgeInsets.only(top: Space.md),
                        child: Semantics(
                          liveRegion: true,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: Space.md, vertical: Space.sm + 2),
                            decoration: BoxDecoration(color: cs.errorContainer, borderRadius: BorderRadius.circular(Radii.sm)),
                            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Icon(Icons.error_outline_rounded, size: 20, color: cs.onErrorContainer),
                              const SizedBox(width: Space.sm),
                              Expanded(child: Text(_error!, style: theme.textTheme.bodyMedium?.copyWith(color: cs.onErrorContainer))),
                            ]),
                          ),
                        ),
                      ),
              ),
              const SizedBox(height: Space.xl),
              FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52), shape: const RoundedRectangleBorder(borderRadius: Radii.dogEar)),
                onPressed: _busy ? null : (_showCookie ? _submitCookie : _submit),
                child: AnimatedSwitcher(
                  duration: Motion.fast,
                  child: _busy
                      ? SizedBox.square(key: const ValueKey('busy'), dimension: 20, child: CircularProgressIndicator(strokeWidth: 2.4, color: cs.onPrimary))
                      : Text(s.tr(_needs2fa ? 'verify' : 'sign_in'), key: ValueKey(_needs2fa)),
                ),
              ),
              if (_needs2fa && !_showCookie)
                TextButton(
                  onPressed: _busy ? null : () => setState(() => _needs2fa = false),
                  child: Text(s.tr('back')),
                ),
            ]),
          ),
        ),
        const SizedBox(height: Space.md),
        TextButton(
          style: TextButton.styleFrom(minimumSize: const Size.fromHeight(NoemtTheme.minTap)),
          onPressed: _busy
              ? null
              : () => setState(() {
                  _showCookie = !_showCookie;
                  _error = null;
                }),
          child: Text(s.tr(_showCookie ? 'use_password' : 'use_cookie'), textAlign: TextAlign.center),
        ),
        const SizedBox(height: Space.sm),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(Icons.offline_pin_outlined, size: 18, color: cs.onSurfaceVariant),
          const SizedBox(width: Space.sm),
          Expanded(child: Text(s.tr('offline_note'), style: theme.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant))),
        ]),
      ]),
    );
    final scroll = SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(Space.xl, Space.sm, Space.xl, Space.xl),
          child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 440), child: Entrance(index: 0, child: form)),
        ),
      ),
    );
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(backgroundColor: Colors.transparent),
      body: Stack(children: [
        const Positioned.fill(child: PaperBackdrop()),
        if (wide)
          Row(children: [
            const Expanded(child: _BrandPanel()),
            Expanded(child: scroll),
          ])
        else
          scroll,
      ]),
    );
  }
}

/// Left half of the wide sign-in layout: ink-teal panel with the brand.
class _BrandPanel extends StatelessWidget {
  const _BrandPanel();
  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.all(Space.lg),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(Radii.xl + 4),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF168276), Color(0xFF083E39)],
        ),
      ),
      child: Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const BrandLogo(size: 112),
          const SizedBox(height: Space.xl),
          Theme(
            data: NoemtTheme.dark(),
            child: const BrandWordmark(size: 44),
          ),
        ]),
      ),
    );
  }
}
