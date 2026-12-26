import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/app_state.dart';
import '../core/supabase_service.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import '../features/v1_pack/compliance_hub.dart';

InputDecoration pimpoFieldDecoration(
  BuildContext context,
  String hint, {
  String? prefixText,
  Widget? suffixIcon,
  int maxLines = 1,
}) {
  return InputDecoration(
    hintText: hint,
    hintStyle: context.pStyle(size: 13, color: context.pMuted),
    prefixText: prefixText,
    prefixStyle: context.pStyle(size: 14, weight: FontWeight.w800, color: context.pAccent),
    suffixIcon: suffixIcon,
    filled: true,
    fillColor: context.pField,
    isDense: true,
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide(color: context.pLine),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide(color: context.pLine),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: const BorderSide(color: PimpoColors.mint, width: 1.5),
    ),
  );
}

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key, required this.controller});

  final PimpoController controller;

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final TextEditingController _email = TextEditingController();
  final TextEditingController _password = TextEditingController();
  final TextEditingController _handle = TextEditingController();
  bool _signUp = false;
  bool _busy = false;
  bool _obscure = true;
  bool _acceptedTerms = false;
  bool _confirmedAge = false;
  String? _error;
  String? _warning;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _handle.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    final String email = _email.text.trim();
    final String password = _password.text.trim();
    if (email.isEmpty) {
      setState(() => _error = 'Enter your email address.');
      return;
    }
    if (password.isEmpty) {
      setState(() => _error = 'Enter your password.');
      return;
    }
    final String rawHandle = _handle.text.trim().replaceAll(RegExp(r'^@+'), '');
    if (_signUp) {
      if (rawHandle.isEmpty) {
        setState(() => _error = 'Choose a handle.');
        return;
      }
      if (!_acceptedTerms || !_confirmedAge) {
        setState(() => _error = 'Accept the Terms & Privacy Policy and confirm you are 13 or older.');
        return;
      }
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    AuthOutcome outcome;
    try {
      if (_signUp) {
        final String derivedName = rawHandle.replaceAll(RegExp(r'[_]+'), ' ').trim();
        outcome = await widget.controller.signUpWithEmail(
          email: email,
          password: password,
          handle: rawHandle,
          displayName: derivedName.isEmpty ? rawHandle : derivedName,
          area: '',
          bio: '',
        );
      } else {
        outcome = await widget.controller.signInWithEmail(email, password);
      }
    } catch (error) {
      final String raw = error.toString().replaceFirst(RegExp(r'^[A-Za-z0-9_.]+Exception:\s*'), '').trim();
      outcome = AuthOutcome.failure(
        raw.isEmpty ? 'Could not sign in. Check your connection and try again.' : raw,
      );
    }
    if (!mounted) return;
    if (outcome.ok && _signUp) {
      unawaited(PimpoConsent.load().then((PimpoConsent consent) {
        if (consent.decided) return widget.controller.setConsentPrefs(consent.toMap());
        return Future<void>.value();
      }));
    }
    setState(() {
      _busy = false;
      _error = outcome.ok ? null : (outcome.error ?? 'Could not sign in. Please try again.');
      _warning = outcome.ok ? outcome.warning : null;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.pBg,
      body: SafeArea(
        child: FocusTraversalGroup(
          child: CallbackShortcuts(
            bindings: <ShortcutActivator, VoidCallback>{
              const SingleActivator(LogicalKeyboardKey.enter): () {
                if (!_busy) unawaited(_submit());
              },
              const SingleActivator(LogicalKeyboardKey.numpadEnter): () {
                if (!_busy) unawaited(_submit());
              },
            },
            child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(18, 24, 18, 28),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 450),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  const Center(child: PimpoLogo(iconSize: 44)),
                  const SizedBox(height: 18),
                  Text(
                    _signUp ? 'Create your account' : 'Welcome back',
                    textAlign: TextAlign.center,
                    style: context.pStyle(size: 26, weight: FontWeight.w800, letterSpacing: -0.6),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _signUp
                        ? 'Join your neighbourhood. Every new account is reviewed by the owner.'
                        : 'Log in to see updates, chats and your contacts.',
                    textAlign: TextAlign.center,
                    style: context.pStyle(size: 13, color: context.pMuted, height: 1.4),
                  ),
                  const SizedBox(height: 20),
                  PimpoSegmented(
                    labels: const <String>['Log In', 'Sign Up'],
                    icons: const <IconData>[Icons.login_rounded, Icons.person_add_alt_1_rounded],
                    selectedIndex: _signUp ? 1 : 0,
                    onChanged: (int index) {
                      if (_busy) return;
                      setState(() {
                        _signUp = index == 1;
                        _error = null;
                        _warning = null;
                      });
                    },
                    expand: true,
                  ),
                  const SizedBox(height: 14),
                  PimpoCard(
                    radius: 22,
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        if (_signUp) ...<Widget>[
                          _label(context, 'Handle'),
                          TextField(
                            controller: _handle,
                            textInputAction: TextInputAction.next,
                            autocorrect: false,
                            onChanged: (_) => setState(() {}),
                            style: context.pStyle(size: 13.5),
                            decoration: pimpoFieldDecoration(context, 'your_handle', prefixText: '@'),
                          ),
                          const SizedBox(height: 12),
                        ],
                        _label(context, 'Email'),
                        TextField(
                          controller: _email,
                          keyboardType: TextInputType.emailAddress,
                          textInputAction: TextInputAction.next,
                          autocorrect: false,
                          style: context.pStyle(size: 13.5),
                          decoration: pimpoFieldDecoration(context, 'you@example.com'),
                        ),
                        const SizedBox(height: 12),
                        _label(context, 'Password'),
                        TextField(
                          controller: _password,
                          obscureText: _obscure,
                          textInputAction: TextInputAction.done,
                          onSubmitted: (_) => unawaited(_submit()),
                          style: context.pStyle(size: 13.5),
                          decoration: pimpoFieldDecoration(
                            context,
                            _signUp ? 'At least 6 characters' : 'Your password',
                            suffixIcon: PimpoIconButton(
                              icon: _obscure ? Icons.visibility_rounded : Icons.visibility_off_rounded,
                              tooltip: _obscure ? 'Show password' : 'Hide password',
                              size: 32,
                              color: context.pMuted,
                              borderColor: Colors.transparent,
                              background: Colors.transparent,
                              onTap: () => setState(() => _obscure = !_obscure),
                            ),
                          ),
                        ),
                        if (_signUp) ...<Widget>[
                          const SizedBox(height: 12),
                          SignupConsentGates(
                            acceptedTerms: _acceptedTerms,
                            confirmedAge: _confirmedAge,
                            onTermsChanged: (bool value) => setState(() => _acceptedTerms = value),
                            onAgeChanged: (bool value) => setState(() => _confirmedAge = value),
                          ),
                        ],
                        if (_error != null) ...<Widget>[
                          const SizedBox(height: 12),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(11),
                            decoration: BoxDecoration(
                              color: PimpoColors.coral.withValues(alpha: 0.10),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: PimpoColors.coral.withValues(alpha: 0.35)),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                const Icon(Icons.error_outline_rounded, size: 17, color: PimpoColors.coral),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    _error!,
                                    style: context.pStyle(size: 12, weight: FontWeight.w600, color: PimpoColors.coral),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                        if (_warning != null) ...<Widget>[
                          const SizedBox(height: 12),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(11),
                            decoration: BoxDecoration(
                              color: PimpoColors.amber.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: PimpoColors.amber.withValues(alpha: 0.40)),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                const Icon(Icons.warning_amber_rounded, size: 17, color: PimpoColors.amber),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    _warning!,
                                    style: context.pStyle(size: 12, weight: FontWeight.w600, color: PimpoColors.amber),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                        const SizedBox(height: 16),
                        GradientButton(
                          label: _busy
                              ? (_signUp ? 'Creating account…' : 'Logging in…')
                              : (_signUp ? 'Create Account' : 'Log In'),
                          icon: _signUp ? Icons.person_add_alt_1_rounded : Icons.login_rounded,
                          height: 48,
                          expand: true,
                          onPressed: _busy ||
                                  (_signUp &&
                                      !(_acceptedTerms &&
                                          _confirmedAge &&
                                          _handle.text.trim().isNotEmpty))
                              ? null
                              : _submit,
                        ),
                        if (_signUp) ...<Widget>[
                          const SizedBox(height: 10),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Icon(Icons.privacy_tip_rounded, size: 14, color: context.pMuted),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  'Your email is only used to verify your account and sign you in. Never shared or sold.',
                                  style: context.pStyle(size: 10.5, color: context.pMuted, height: 1.35),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  const SizedBox(height: 6),
                  Center(
                    child: TextButton.icon(
                      onPressed: () => unawaited(
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => LegalHubScreen(controller: widget.controller),
                          ),
                        ),
                      ),
                      icon: const Icon(Icons.balance_rounded, size: 15, color: PimpoColors.cobalt),
                      label: Text(
                        'Legal & Privacy Hub',
                        style: context.pStyle(size: 11, weight: FontWeight.w800, color: PimpoColors.cobalt),
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _signUp
                        ? 'After signing up, the owner will approve your account. You can check status anytime.'
                        : 'Private by default — your contacts stay on this device.',
                    textAlign: TextAlign.center,
                    style: context.pStyle(size: 11.5, color: context.pMuted, height: 1.4),
                  ),
                ],
              ),
            ),
          ),
        ),
          ),
          ),
      ),
    );
  }

  Widget _label(BuildContext context, String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(text, style: context.pStyle(size: 11.5, weight: FontWeight.w800)),
    );
  }
}

class PendingApprovalScreen extends StatefulWidget {
  const PendingApprovalScreen({super.key, required this.controller});

  final PimpoController controller;

  @override
  State<PendingApprovalScreen> createState() => _PendingApprovalScreenState();
}

class _PendingApprovalScreenState extends State<PendingApprovalScreen> {
  bool _checking = false;

  Future<void> _refreshStatus() async {
    if (_checking) return;
    setState(() => _checking = true);
    final String status = await widget.controller.refreshAccountStatus();
    if (!mounted) return;
    setState(() => _checking = false);
    if (status == 'pending') {
      showPimpoToast(context, 'Still waiting for owner approval.');
    } else if (status == 'approved') {
      showPimpoToast(context, 'Approved! Welcome to Pimpo.');
    } else if (status == 'rejected') {
      showPimpoToast(context, 'Access was not approved.', coral: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final PimpoController c = widget.controller;
    final UserProfile? own = c.myProfile;
    final String handleText = (own?.handle.isNotEmpty == true) ? '@${own!.handle}' : (c.handleLabel.isEmpty ? '' : c.handleLabel);
    return Scaffold(
      backgroundColor: context.pBg,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: PimpoCard(
                radius: 24,
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    const PimpoLogo(iconSize: 38),
                    const SizedBox(height: 22),
                    Container(
                      width: 72,
                      height: 72,
                      decoration: BoxDecoration(
                        color: PimpoColors.amber.withValues(alpha: context.pDark ? 0.18 : 0.16),
                        shape: BoxShape.circle,
                        border: Border.all(color: PimpoColors.amber.withValues(alpha: 0.5), width: 1.5),
                      ),
                      child: const Icon(Icons.hourglass_top_rounded, size: 34, color: PimpoColors.amber),
                    ),
                    const SizedBox(height: 18),
                    Text(
                      'Waiting for Owner Approval',
                      textAlign: TextAlign.center,
                      style: context.pStyle(size: 22, weight: FontWeight.w800, letterSpacing: -0.4),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Your account is ready and waiting for the owner to approve it. This screen unlocks automatically as soon as you are approved.',
                      textAlign: TextAlign.center,
                      style: context.pStyle(size: 13, color: context.pMuted, height: 1.5),
                    ),
                    if (c.profileSyncError != null) ...<Widget>[
                      const SizedBox(height: 14),
                      PimpoNoticeBanner(
                        title: 'Profile not synced',
                        message: c.profileSyncError!,
                        icon: Icons.cloud_off_rounded,
                        actionLabel: 'Retry',
                        busy: c.profileSyncing,
                        onAction: () => unawaited(c.retryProfileSync()),
                      ),
                    ],
                    const SizedBox(height: 18),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(13),
                      decoration: BoxDecoration(
                        color: context.pField,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: context.pLine),
                      ),
                      child: Column(
                        children: <Widget>[
                          if (c.displayName.trim().isNotEmpty)
                            Text(c.displayName, style: context.pStyle(size: 14, weight: FontWeight.w800)),
                          if (handleText.isNotEmpty) ...<Widget>[
                            const SizedBox(height: 2),
                            Text(handleText, style: context.pStyle(size: 12.5, weight: FontWeight.w700, color: context.pAccent)),
                          ],
                          if (c.accountEmail.isNotEmpty) ...<Widget>[
                            const SizedBox(height: 4),
                            Text(c.accountEmail, style: context.pStyle(size: 11.5, color: context.pMuted)),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 18),
                    GradientButton(
                      label: _checking ? 'Checking status…' : 'Refresh Status',
                      icon: Icons.refresh_rounded,
                      height: 48,
                      expand: true,
                      onPressed: _checking ? null : _refreshStatus,
                    ),
                    const SizedBox(height: 8),
                    TextButton(
                      onPressed: () => unawaited(c.signOut()),
                      child: Text(
                        'Sign Out',
                        style: context.pStyle(size: 12.5, weight: FontWeight.w700, color: context.pMuted),
                      ),
                    ),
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

class AccessDeniedScreen extends StatelessWidget {
  const AccessDeniedScreen({super.key, required this.controller});

  final PimpoController controller;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.pBg,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 430),
              child: PimpoCard(
                radius: 24,
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Container(
                      width: 72,
                      height: 72,
                      decoration: BoxDecoration(
                        color: PimpoColors.coral.withValues(alpha: context.pDark ? 0.18 : 0.13),
                        shape: BoxShape.circle,
                        border: Border.all(color: PimpoColors.coral.withValues(alpha: 0.45), width: 1.5),
                      ),
                      child: const Icon(Icons.block_rounded, size: 34, color: PimpoColors.coral),
                    ),
                    const SizedBox(height: 18),
                    Text(
                      'Access Denied',
                      textAlign: TextAlign.center,
                      style: context.pStyle(size: 23, weight: FontWeight.w800, letterSpacing: -0.4),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Your account request was not approved by the owner. If you think this is a mistake, please contact the owner.',
                      textAlign: TextAlign.center,
                      style: context.pStyle(size: 13, color: context.pMuted, height: 1.5),
                    ),
                    const SizedBox(height: 20),
                    GradientButton(
                      label: 'Sign Out',
                      icon: Icons.logout_rounded,
                      height: 46,
                      expand: true,
                      gradient: PimpoColors.coralGradient,
                      foreground: Colors.white,
                      onPressed: () => unawaited(controller.signOut()),
                    ),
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

class VerifyEmailScreen extends StatefulWidget {
  const VerifyEmailScreen({super.key, required this.controller});

  final PimpoController controller;

  @override
  State<VerifyEmailScreen> createState() => _VerifyEmailScreenState();
}

class _VerifyEmailScreenState extends State<VerifyEmailScreen> {
  bool _sending = false;
  String? _notice;
  bool _noticeCoral = false;

  Future<void> _resend() async {
    if (_sending) return;
    setState(() {
      _sending = true;
      _notice = null;
    });
    final String? error = await widget.controller.resendVerificationLink();
    if (!mounted) return;
    setState(() {
      _sending = false;
      _notice = error ?? 'Verification link sent. Check your inbox and spam folder.';
      _noticeCoral = error != null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final String email = widget.controller.pendingVerificationEmail.isNotEmpty
        ? widget.controller.pendingVerificationEmail
        : widget.controller.accountEmail;
    return Scaffold(
      backgroundColor: context.pBg,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: PimpoCard(
                radius: 24,
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    const PimpoLogo(iconSize: 38),
                    const SizedBox(height: 20),
                    Container(
                      width: 72,
                      height: 72,
                      decoration: BoxDecoration(
                        color: PimpoColors.teal.withValues(alpha: context.pDark ? 0.16 : 0.12),
                        shape: BoxShape.circle,
                        border: Border.all(color: PimpoColors.teal.withValues(alpha: 0.55), width: 1.5),
                      ),
                      child: const Icon(Icons.mark_email_unread_rounded, size: 32, color: PimpoColors.mint),
                    ),
                    const SizedBox(height: 18),
                    Text(
                      'Verify your email first',
                      textAlign: TextAlign.center,
                      style: context.pStyle(size: 22, weight: FontWeight.w800, letterSpacing: -0.4),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      email.isEmpty
                          ? 'Open the confirmation link we emailed you, then log in.'
                          : 'We sent a confirmation link to $email. Open it, then log in.',
                      textAlign: TextAlign.center,
                      style: context.pStyle(size: 13, color: context.pMuted, height: 1.5),
                    ),
                    if (_notice != null) ...<Widget>[
                      const SizedBox(height: 14),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(11),
                        decoration: BoxDecoration(
                          color: (_noticeCoral ? PimpoColors.coral : PimpoColors.mint).withValues(alpha: 0.10),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: (_noticeCoral ? PimpoColors.coral : PimpoColors.mint).withValues(alpha: 0.35),
                          ),
                        ),
                        child: Text(
                          _notice!,
                          textAlign: TextAlign.center,
                          style: context.pStyle(
                            size: 12,
                            weight: FontWeight.w600,
                            color: _noticeCoral ? PimpoColors.coral : context.pAccent,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 18),
                    GradientButton(
                      label: _sending ? 'Sending…' : 'Resend Link',
                      icon: Icons.send_rounded,
                      height: 48,
                      expand: true,
                      onPressed: _sending ? null : _resend,
                    ),
                    const SizedBox(height: 8),
                    TextButton(
                      onPressed: () => unawaited(widget.controller.cancelVerification()),
                      child: Text(
                        'Back to Log In',
                        style: context.pStyle(size: 12.5, weight: FontWeight.w700, color: context.pMuted),
                      ),
                    ),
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

class BootErrorScreen extends StatelessWidget {
  const BootErrorScreen({super.key, required this.controller});

  final PimpoController controller;

  Future<void> _signOut(BuildContext context) async {
    await controller.signOut();
    if (context.mounted) {
      showPimpoToast(context, 'Signed out.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.pBg,
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(22),
          child: Container(
            padding: const EdgeInsets.fromLTRB(18, 22, 18, 18),
            decoration: BoxDecoration(
              color: context.pCard,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: context.pLine),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const PimpoLogo(iconSize: 40),
                const SizedBox(height: 16),
                Text(
                  'Could not load your account',
                  textAlign: TextAlign.center,
                  style: context.pStyle(size: 16, weight: FontWeight.w800),
                ),
                const SizedBox(height: 6),
                Text(
                  'Your connection seems slow or offline. Retry in a moment, or sign out and log back in.',
                  textAlign: TextAlign.center,
                  style: context.pStyle(size: 12, color: context.pMuted, height: 1.45),
                ),
                const SizedBox(height: 18),
                GradientButton(
                  label: 'Retry',
                  icon: Icons.refresh_rounded,
                  height: 46,
                  expand: true,
                  onPressed: () => unawaited(controller.retryBoot()),
                ),
                const SizedBox(height: 8),
                PimpoOutlineButton(
                  label: 'SIGN OUT',
                  icon: Icons.logout_rounded,
                  color: PimpoColors.coral,
                  expand: true,
                  onPressed: () => unawaited(_signOut(context)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class AccountLoadingScreen extends StatelessWidget {
  const AccountLoadingScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.pBg,
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const PimpoLogo(iconSize: 40),
            const SizedBox(height: 20),
            const SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(strokeWidth: 2.4, color: PimpoColors.mint),
            ),
            const SizedBox(height: 12),
            Text('Checking your account…', style: context.pStyle(size: 12.5, color: context.pMuted)),
          ],
        ),
      ),
    );
  }
}
