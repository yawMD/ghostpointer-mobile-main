import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../core/protocol.dart';
import '../services/api.dart';
import '../services/remote_link.dart';
import '../services/storage.dart';
import '../ui/theme.dart';
import 'sign_in.dart';

/// Not paired yet: scan the QR code shown on the computer (Agents → Your phone → Pair a phone).
class WelcomeScreen extends StatefulWidget {
  const WelcomeScreen({super.key, required this.onPaired});
  final VoidCallback onPaired;

  @override
  State<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends State<WelcomeScreen> {
  bool _isBusy = false;
  String? _problem;

  Future<void> _useInvite(PairingInvite invite) async {
    setState(() {
      _isBusy = true;
      _problem = null;
    });
    try {
      var session = await loadSession();
      if (session == null || session.server != invite.server) {
        if (!mounted) return;
        session = await Navigator.of(context).push<Session>(MaterialPageRoute(builder: (_) => SignInScreen(server: invite.server, desktopName: invite.desktopName)));
        if (session == null) return;
        await saveSession(session);
      }
      await pairWith(invite, session);
      widget.onPaired();
    } on ApiError catch (error) {
      if (error.isSignedOut) await signOut();
      setState(() => _problem = error.isSignedOut ? 'Sign in again, then scan the code again.' : error.message);
    } catch (error) {
      setState(() => _problem = "Couldn't pair: $error");
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _scan() async {
    final text = await Navigator.of(context).push<String>(MaterialPageRoute(builder: (_) => const ScanScreen()));
    if (text == null) return;
    final invite = parsePairingLink(text);
    if (invite == null) return setState(() => _problem = "That isn't a Ghostpointer pairing code. On your computer, open Agents → Your phone → Pair a phone.");
    await _useInvite(invite);
  }

  Future<void> _paste() async {
    final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text ?? '';
    final invite = parsePairingLink(text);
    if (invite == null) return setState(() => _problem = 'There is no pairing link on the clipboard.');
    await _useInvite(invite);
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: pagePadding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Spacer(),
              Text('Ghostpointer', style: text.headlineLarge?.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(height: 12),
              Text('Follow the agent on your computer from anywhere: see what it is doing, answer its questions, approve what it wants to send, or stop it.', style: text.bodyLarge),
              const SizedBox(height: 12),
              Text('On your computer, open Agents → Your phone → Pair a phone, then scan the code.', style: text.bodyMedium),
              const SizedBox(height: 8),
              Text("Everything between your computer and this phone is sealed on the two devices. Ghostpointer's server can't read it.", style: text.bodySmall),
              const Spacer(),
              if (_problem != null) ...[Text(_problem!, style: text.bodyMedium?.copyWith(fontWeight: FontWeight.w600)), const SizedBox(height: 12)],
              FilledButton(onPressed: _isBusy ? null : _scan, child: _isBusy ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2)) : const Text('Scan the code')),
              const SizedBox(height: 8),
              TextButton(onPressed: _isBusy ? null : _paste, child: const Text('Paste a pairing link')),
            ],
          ),
        ),
      ),
    );
  }
}

/// The camera, until a QR code is read.
class ScanScreen extends StatefulWidget {
  const ScanScreen({super.key});

  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<ScanScreen> {
  bool _isDone = false;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Scan the code')),
    body: MobileScanner(
      onDetect: (capture) {
        final value = capture.barcodes.map((barcode) => barcode.rawValue).whereType<String>().firstOrNull;
        if (value == null || _isDone) return;
        _isDone = true;
        Navigator.of(context).pop(value);
      },
    ),
  );
}
