import 'package:flutter/material.dart';

import 'screens/home.dart';
import 'screens/welcome.dart';
import 'services/app_lock.dart';
import 'services/remote_link.dart';
import 'services/storage.dart';
import 'ui/theme.dart';

void main() => runApp(const GhostpointerApp());

class GhostpointerApp extends StatefulWidget {
  const GhostpointerApp({super.key});

  @override
  State<GhostpointerApp> createState() => _GhostpointerAppState();
}

class _GhostpointerAppState extends State<GhostpointerApp> with WidgetsBindingObserver {
  final _lock = AppLock();
  bool _isCovered = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Covered in the app switcher; locked again after a minute away.
    setState(() => _isCovered = state != AppLifecycleState.resumed);
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) _lock.left();
    if (state == AppLifecycleState.resumed) _lock.returned();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Ghostpointer',
    theme: lightTheme(),
    darkTheme: darkTheme(),
    builder: (context, child) => Stack(
      children: [
        ValueListenableBuilder<bool>(valueListenable: _lock.isLocked, builder: (context, isLocked, _) => isLocked ? LockScreen(lock: _lock) : child!),
        if (_isCovered) const Positioned.fill(child: _Cover()),
      ],
    ),
    home: Root(lock: _lock),
  );
}

class _Cover extends StatelessWidget {
  const _Cover();

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: Theme.of(context).scaffoldBackgroundColor,
    child: Center(child: Text('Ghostpointer', style: Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w700))),
  );
}

/// Locked: nothing of the app shows until Face ID / Touch ID / the passcode.
class LockScreen extends StatefulWidget {
  const LockScreen({super.key, required this.lock});
  final AppLock lock;

  @override
  State<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<LockScreen> {
  bool? _isAvailable;

  @override
  void initState() {
    super.initState();
    widget.lock.isAvailable().then((isAvailable) {
      if (!mounted) return;
      setState(() => _isAvailable = isAvailable);
      // Debug builds wait for a button (the simulator's prompt can hang); release builds ask at once.
      if (isAvailable && !AppLock.isDevelopmentBuild) widget.lock.unlock('Unlock Ghostpointer');
    });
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
              const Icon(Icons.lock_outline, size: 48),
              const SizedBox(height: 16),
              Text('Ghostpointer is locked', style: text.headlineSmall, textAlign: TextAlign.center),
              const SizedBox(height: 8),
              Text(
                _isAvailable == false
                    ? 'Set a passcode on this phone (Settings → Face ID & Passcode) to use Ghostpointer. It can approve what the agent does on your computer, so it only opens for you.'
                    : 'It can approve what the agent does on your computer, so it only opens for you.',
                style: text.bodyMedium,
                textAlign: TextAlign.center,
              ),
              const Spacer(),
              if (_isAvailable == true) FilledButton(onPressed: () => widget.lock.unlock('Unlock Ghostpointer'), child: const Text('Unlock')),
              if (AppLock.isDevelopmentBuild) ...[
                const SizedBox(height: 8),
                OutlinedButton(onPressed: widget.lock.unlockForDevelopment, child: const Text('Development: open without checking')),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Paired and signed in: the desktop. Otherwise: pair one.
class Root extends StatefulWidget {
  const Root({super.key, required this.lock});
  final AppLock lock;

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
    final link = session != null && desktop != null ? RemoteLink(session: session, keyPair: await loadOrCreateKeyPair(), desktop: desktop, confirmOwner: widget.lock.confirm) : null;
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
