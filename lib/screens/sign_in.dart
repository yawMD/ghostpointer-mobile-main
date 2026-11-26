import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../services/api.dart';
import '../services/remote_link.dart';
import '../services/storage.dart';
import '../ui/theme.dart';

/// Sign in with the same email as on the computer: a link is emailed, and this screen waits for it
/// to be opened. Pops with the session.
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
  bool _isBusy = false;
  String? _problem;

  @override
  void dispose() {
    _poll?.cancel();
    _email.dispose();
    _devToken.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    final email = _email.text.trim();
    if (!email.contains('@')) return setState(() => _problem = 'Enter your email.');
    setState(() {
      _isBusy = true;
      _problem = null;
    });
    try {
      final request = await Api.startSignIn(widget.server, email);
      setState(() => _isWaiting = true);
      _poll = Timer.periodic(const Duration(seconds: 2), (timer) async {
        try {
          final result = await Api.pollSignIn(widget.server, request.requestId, request.pollSecret, 'Ghostpointer for ${deviceName()}');
          if (result == null || !mounted) return;
          timer.cancel();
          Navigator.of(context).pop(Session(server: widget.server, token: result.token, email: result.email));
        } on ApiError catch (error) {
          timer.cancel();
          if (mounted) setState(() => (_problem = error.message, _isWaiting = false));
        } catch (_) {
          // A dropped poll: try again on the next tick.
        }
      });
    } on ApiError catch (error) {
      setState(() => _problem = error.message);
    } catch (_) {
      setState(() => _problem = "Couldn't reach Ghostpointer. Check your connection.");
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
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
            Text('Use the same email you signed in with on ${widget.desktopName}.', style: text.bodyLarge),
            const SizedBox(height: 16),
            if (!_isWaiting) ...[
              TextField(controller: _email, keyboardType: TextInputType.emailAddress, autofillHints: const [AutofillHints.email], decoration: const InputDecoration(labelText: 'Email'), onSubmitted: (_) => _start()),
              const SizedBox(height: 16),
              FilledButton(onPressed: _isBusy ? null : _start, child: const Text('Email me a sign-in link')),
            ] else ...[
              Text('Check your email and open the link (on this phone or any other device). This screen continues by itself.', style: text.bodyMedium),
              const SizedBox(height: 16),
              const Center(child: CircularProgressIndicator()),
            ],
            if (_problem != null) ...[const SizedBox(height: 16), Text(_problem!, style: text.bodyMedium?.copyWith(fontWeight: FontWeight.w600))],
            // The development server's token (debug builds only; the server takes it only on this computer).
            if (kDebugMode && !_isWaiting) ...[
              const SizedBox(height: 40),
              Text('Development', style: text.labelLarge),
              const SizedBox(height: 8),
              TextField(controller: _devToken, decoration: const InputDecoration(labelText: 'DEV_ACCESS_TOKEN')),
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
