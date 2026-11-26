import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/api.dart';
import '../services/remote_link.dart';
import '../services/storage.dart';
import '../ui/theme.dart';

/// Sign in with the same account as on the computer. Clerk (as on the computer): its page opens in
/// a browser over the app, and this screen waits for the server to say it's done. Or an email link.
/// Either way the session comes only to this app, which started the sign-in. Pops with the session.
class SignInScreen extends StatefulWidget {
  const SignInScreen({super.key, required this.server, required this.desktopName});
  final String server;
  final String desktopName;

  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen> {
  final _email = TextEditingController();
  final _devToken = TextEditingController();
  Timer? _poll;
  bool _isWaiting = false;
  bool _isBrowserSignIn = false;
  bool _isBusy = false;
  String? _problem;

  /// False once the server says it has no Clerk sign-in (email links only).
  bool _hasClerk = true;
  bool _showsEmail = false;

  @override
  void dispose() {
    _poll?.cancel();
    _email.dispose();
    _devToken.dispose();
    super.dispose();
  }

  /// Polls until the sign-in started here finishes (in the browser or by email), then pops with it.
  void _waitFor(String requestId, String pollSecret, {required bool isBrowser}) {
    setState(() => (_isWaiting = true, _isBrowserSignIn = isBrowser));
    _poll?.cancel();
    _poll = Timer.periodic(const Duration(seconds: 2), (timer) async {
      try {
        final result = await Api.pollSignIn(widget.server, requestId, pollSecret, 'Ghostpointer for ${deviceName()}');
        if (result == null || !mounted) return;
        timer.cancel();
        if (isBrowser) await closeInAppWebView().catchError((_) {});
        if (mounted) Navigator.of(context).pop(Session(server: widget.server, token: result.token, email: result.email));
      } on ApiError catch (error) {
        timer.cancel();
        if (mounted) setState(() => (_problem = error.message, _isWaiting = false));
      } catch (_) {
        // A dropped poll: try again on the next tick.
      }
    });
  }

  Future<void> _run(Future<void> Function() work) async {
    setState(() => (_isBusy = true, _problem = null));
    try {
      await work();
    } on ApiError catch (error) {
      setState(() => _problem = error.message);
    } catch (_) {
      setState(() => _problem = "Couldn't reach Ghostpointer. Check your connection.");
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _signInWithClerk() => _run(() async {
    final request = await Api.startClerkSignIn(widget.server);
    if (request == null) {
      setState(() => (_hasClerk = false, _showsEmail = true));
      return;
    }
    if (!await launchUrl(request.signInUrl, mode: LaunchMode.inAppBrowserView)) throw const ApiError("Couldn't open the sign-in page.");
    _waitFor(request.requestId, request.pollSecret, isBrowser: true);
  });

  Future<void> _signInWithEmail() async {
    final email = _email.text.trim();
    if (!email.contains('@')) return setState(() => _problem = 'Enter your email.');
    await _run(() async {
      final request = await Api.startSignIn(widget.server, email);
      _waitFor(request.requestId, request.pollSecret, isBrowser: false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Sign in')),
      body: SafeArea(
        child: ListView(
          padding: pagePadding,
          children: [
            Text('Use the same account you signed in with on ${widget.desktopName}.', style: text.bodyLarge),
            const SizedBox(height: 16),
            if (_isWaiting) ...[
              Text(
                _isBrowserSignIn ? 'Finish signing in on the page that opened. This screen continues by itself.' : 'Check your email and open the link (on this phone or any other device). This screen continues by itself.',
                style: text.bodyMedium,
              ),
              const SizedBox(height: 16),
              const Center(child: CircularProgressIndicator()),
              const SizedBox(height: 16),
              TextButton(
                onPressed: () {
                  _poll?.cancel();
                  setState(() => _isWaiting = false);
                },
                child: const Text('Start again'),
              ),
            ] else ...[
              if (_hasClerk && !_showsEmail) ...[
                FilledButton(onPressed: _isBusy ? null : _signInWithClerk, child: const Text('Sign in')),
                const SizedBox(height: 8),
                TextButton(onPressed: () => setState(() => _showsEmail = true), child: const Text('Use an email link instead')),
              ],
              if (!_hasClerk) ...[Text('This server signs in with email links.', style: text.bodySmall), const SizedBox(height: 12)],
              if (_showsEmail) ...[
                TextField(controller: _email, keyboardType: TextInputType.emailAddress, autofillHints: const [AutofillHints.email], decoration: const InputDecoration(labelText: 'Email'), onSubmitted: (_) => _signInWithEmail()),
                const SizedBox(height: 16),
                FilledButton(onPressed: _isBusy ? null : _signInWithEmail, child: const Text('Email me a sign-in link')),
                if (_hasClerk) TextButton(onPressed: () => setState(() => _showsEmail = false), child: const Text('Back')),
              ],
            ],
            if (_problem != null) ...[const SizedBox(height: 16), Text(_problem!, style: text.bodyMedium?.copyWith(fontWeight: FontWeight.w600))],
            // The development server's token (debug builds only; the server takes it only on this computer).
            if (kDebugMode && !_isWaiting) ...[
              const SizedBox(height: 40),
              Text('Development', style: text.labelLarge),
              const SizedBox(height: 8),
              TextField(controller: _devToken, obscureText: true, decoration: const InputDecoration(labelText: 'DEV_ACCESS_TOKEN')),
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: () {
                  final token = _devToken.text.trim();
                  if (token.isNotEmpty) Navigator.of(context).pop(Session(server: widget.server, token: token, email: 'development'));
                },
                child: const Text('Use the development token'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
