import 'package:flutter/material.dart';

import 'screens/home.dart';
import 'screens/welcome.dart';
import 'services/remote_link.dart';
import 'services/storage.dart';
import 'ui/theme.dart';

void main() => runApp(const GhostpointerApp());

class GhostpointerApp extends StatelessWidget {
  const GhostpointerApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(title: 'Ghostpointer', theme: lightTheme(), darkTheme: darkTheme(), home: const Root());
}

/// Paired and signed in: the desktop. Otherwise: pair one.
class Root extends StatefulWidget {
  const Root({super.key});

  @override
  State<Root> createState() => _RootState();
}

class _RootState extends State<Root> {
  RemoteLink? _link;
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final session = await loadSession();
    final desktop = await loadPairedDesktop();
    final link = session != null && desktop != null ? RemoteLink(session: session, keyPair: await loadOrCreateKeyPair(), desktop: desktop) : null;
    link?.start();
    if (!mounted) return link?.dispose();
    setState(() {
      _link?.dispose();
      _link = link;
      _isLoading = false;
    });
  }

  @override
  void dispose() {
    _link?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    final link = _link;
    return link == null ? WelcomeScreen(onPaired: _load) : HomeScreen(key: ValueKey(link), link: link, onLeave: _load);
  }
}
