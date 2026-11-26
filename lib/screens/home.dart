import 'dart:async';

import 'package:flutter/material.dart';

import '../core/phone_model.dart';
import '../core/protocol.dart';
import '../services/remote_link.dart';
import '../services/storage.dart';
import '../ui/screen_picture.dart';
import '../ui/theme.dart';
import 'history.dart';
import 'listen.dart';
import 'new_task.dart';
import 'processes.dart';
import 'slideshow.dart';

/// The paired desktop's agent, live: what it's doing, the card it's waiting on, its steps, Stop.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.link, required this.onLeave});
  final RemoteLink link;

  /// Unpaired or signed out: back to pairing.
  final VoidCallback onLeave;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.link.model.addListener(_showNotice);
  }

  /// Something asked from here didn't happen (e.g. a task is already running): say why, once.
  void _showNotice() {
    final notice = widget.link.model.value.notice;
    if (notice == null || !mounted) return;
    widget.link.noticeShown();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(notice.text), behavior: SnackBarBehavior.floating));
  }

  void _open(Widget screen) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));

  void _openSettings(RemoteState state) => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (context) => ValueListenableBuilder<PhoneModel>(
      valueListenable: widget.link.model,
      builder: (context, model, _) => SafeArea(child: Padding(padding: const EdgeInsets.fromLTRB(20, 0, 20, 16), child: SettingSwitches(link: widget.link, state: model.state ?? state))),
    ),
  );

  @override
  void dispose() {
    widget.link.model.removeListener(_showNotice);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // The stream usually dies in the background: reconnect as soon as the app is back.
    if (state == AppLifecycleState.resumed) widget.link.reconnectNow();
  }

  Future<void> _menu(String choice) async {
    if (choice == 'unpair') {
      final isSure = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('Unpair ${widget.link.desktop.name}?'),
          content: const Text('This phone stops seeing the agent. You can pair again any time with a new code.'),
          actions: [TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')), TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Unpair'))],
        ),
      );
      if (isSure != true) return;
      await widget.link.unpair();
      widget.onLeave();
    } else if (choice == 'sign-out') {
      // Ends the sign-in on the server too, which removes this phone from the computer.
      await widget.link.signOutEverywhere();
      widget.onLeave();
    }
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<PhoneModel>(
    valueListenable: widget.link.model,
    builder: (context, model, _) {
      if (model.connection == Connection.unpaired || model.connection == Connection.signedOut) return _Gone(model: model, onLeave: widget.onLeave);
      final state = model.state;
      final card = model.card;
      return Scaffold(
        appBar: AppBar(
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [Text(state?.desktopName ?? widget.link.desktop.name), _ConnectionLine(model: model)],
          ),
          actions: [
            if (state != null) IconButton(tooltip: 'New task', onPressed: state.isRunning ? null : () => _open(NewTaskScreen(link: widget.link)), icon: const Icon(Icons.add)),
            PopupMenuButton<String>(
              onSelected: (choice) => switch (choice) {
                'watch-me' => _open(ProcessesScreen(link: widget.link)),
                'history' => _open(HistoryScreen(link: widget.link)),
                'listen' => _open(ListenScreen(api: widget.link.api)),
                'settings' => state == null ? null : _openSettings(state),
                _ => _menu(choice),
              },
              itemBuilder: (_) => [
                if (state != null) ...const [
                  PopupMenuItem(value: 'watch-me', child: Text('Watch me processes')),
                  PopupMenuItem(value: 'history', child: Text('Earlier tasks')),
                  PopupMenuItem(value: 'listen', child: Text('Listen')),
                  PopupMenuItem(value: 'settings', child: Text('Settings')),
                  PopupMenuDivider(),
                ],
                const PopupMenuItem(value: 'unpair', child: Text('Unpair this computer')),
                const PopupMenuItem(value: 'sign-out', child: Text('Sign out')),
              ],
            ),
          ],
        ),
        body: SafeArea(
          child: state == null
              ? ListView(
                  padding: pagePadding,
                  children: [
                    if (model.problem != null) Text(model.problem!, style: const TextStyle(fontWeight: FontWeight.w600)),
                    const Padding(padding: EdgeInsets.only(top: 80), child: Center(child: Text('Waiting for your computer…'))),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Pinned: what the agent is doing and its screen stay in view while the card,
                    // a question's answer box or the message box below are in use.
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (model.problem != null) ...[Text(model.problem!, style: const TextStyle(fontWeight: FontWeight.w600)), const SizedBox(height: 8)],
                          _TaskHeader(state: state),
                          if (model.visibleSlides.isNotEmpty) ...[
                            const SizedBox(height: 12),
                            _LiveView(slides: model.visibleSlides, link: widget.link, isRunning: state.isRunning, maxPictureHeight: livePictureHeight(context)),
                          ],
                          const SizedBox(height: 8),
                        ],
                      ),
                    ),
                    const Divider(height: 1),
                    Expanded(
                      child: ListView(
                        padding: pagePadding,
                        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                        children: [
                          if (!state.isRunning) ...[
                            FilledButton.icon(onPressed: () => _open(NewTaskScreen(link: widget.link)), icon: const Icon(Icons.add), label: const Text('New task')),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                Expanded(child: OutlinedButton.icon(onPressed: () => _open(ProcessesScreen(link: widget.link)), icon: const Icon(Icons.replay_circle_filled_outlined), label: const Text('Watch me'))),
                                const SizedBox(width: 8),
                                Expanded(child: OutlinedButton.icon(onPressed: () => _open(HistoryScreen(link: widget.link)), icon: const Icon(Icons.history), label: const Text('Earlier tasks'))),
                              ],
                            ),
                            const SizedBox(height: 8),
                            OutlinedButton.icon(onPressed: () => _open(ListenScreen(api: widget.link.api)), icon: const Icon(Icons.hearing), label: const Text('Listen')),
                            const SizedBox(height: 24),
                          ],
                          if (card != null) ...[CardPanel(key: ValueKey(card.id), card: card, link: widget.link), const SizedBox(height: 24)],
                          if (state.log.isNotEmpty) Text('Steps', style: Theme.of(context).textTheme.titleSmall),
                          ...state.log.reversed.map((entry) => _LogRow(entry: entry)),
                        ],
                      ),
                    ),
                  ],
                ),
        ),
        bottomNavigationBar: state == null ? null : _BottomBar(state: state, card: card, link: widget.link),
      );
    },
  );
}

/// The message box (while the agent works, or to follow up once it's done) and Stop.
class _BottomBar extends StatefulWidget {
  const _BottomBar({required this.state, required this.card, required this.link});
  final RemoteState state;
  final RemoteCard? card;
  final RemoteLink link;

  @override
  State<_BottomBar> createState() => _BottomBarState();
}

class _BottomBarState extends State<_BottomBar> {
  final _text = TextEditingController();
  bool _isSending = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _text.text.trim();
    if (text.isEmpty || _isSending) return;
    setState(() => _isSending = true);
    await widget.link.sendMessage(text);
    if (!mounted) return;
    // Kept if it couldn't be sent (the problem shows above), so nothing typed is lost.
    if (widget.link.model.value.problem == null) _text.clear();
    setState(() => _isSending = false);
  }

  @override
  Widget build(BuildContext context) {
    final hint = composerHint(widget.state, widget.card);
    if (hint == null && !widget.state.isRunning) return const SizedBox.shrink();
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 8, 20, 12 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (hint != null)
              TextField(
                controller: _text,
                minLines: 1,
                maxLines: 5,
                maxLength: 4000,
                textCapitalization: TextCapitalization.sentences,
                textInputAction: TextInputAction.send,
                onSubmitted: (_) => _send(),
                decoration: InputDecoration(
                  hintText: hint,
                  counterText: '',
                  suffixIcon: IconButton(
                    tooltip: 'Send',
                    onPressed: _isSending ? null : _send,
                    icon: _isSending ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.arrow_upward),
                  ),
                ),
              ),
            if (widget.state.isRunning) ...[
              if (hint != null) const SizedBox(height: 8),
              OutlinedButton.icon(onPressed: widget.link.stopAgent, icon: const Icon(Icons.stop), label: const Text('Stop the agent')),
            ],
          ],
        ),
      ),
    );
  }
}

/// How tall the pinned live picture may be: a third of the screen, less while the keyboard is up
/// (so the card or the box being typed in still fits below it).
double livePictureHeight(BuildContext context) {
  final media = MediaQuery.of(context);
  final available = media.size.height - media.padding.vertical;
  return media.viewInsets.bottom > 0 ? (available - media.viewInsets.bottom) * 0.28 : available * 0.34;
}

/// The latest screenshot, with the cursor flying to where the agent acts. Tap for every step.
class _LiveView extends StatelessWidget {
  const _LiveView({required this.slides, required this.link, required this.isRunning, required this.maxPictureHeight});
  final List<Slide> slides;
  final RemoteLink link;
  final bool isRunning;
  final double maxPictureHeight;

  @override
  Widget build(BuildContext context) {
    final last = slides.length - 1;
    final text = Theme.of(context).textTheme;
    return GestureDetector(
      onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => SlideshowScreen(link: link, initialIndex: last))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: maxPictureHeight),
              child: ScreenPicture(slide: slides[last], from: pointBefore(slides, last)),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              if (isRunning) ...[const Icon(Icons.circle, size: 8), const SizedBox(width: 6), Text('LIVE', style: text.labelSmall?.copyWith(letterSpacing: 1))],
              if (isRunning) const SizedBox(width: 10),
              Expanded(child: Text(slides[last].pointer?.label ?? 'Looking at the screen', style: text.bodySmall, maxLines: 1, overflow: TextOverflow.ellipsis)),
              Text('All ${slides.length} steps ›', style: text.bodySmall?.copyWith(fontWeight: FontWeight.w600)),
            ],
          ),
        ],
      ),
    );
  }
}

class _ConnectionLine extends StatelessWidget {
  const _ConnectionLine({required this.model});
  final PhoneModel model;

  @override
  Widget build(BuildContext context) {
    final label = switch (model.connection) {
      Connection.live => 'Connected',
      Connection.connecting => 'Connecting…',
      _ => 'Offline: reconnecting…',
    };
    return Row(
      children: [
        Icon(model.connection == Connection.live ? Icons.circle : Icons.circle_outlined, size: 8),
        const SizedBox(width: 6),
        Text(label, style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }
}

class _TaskHeader extends StatelessWidget {
  const _TaskHeader({required this.state});
  final RemoteState state;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(statusLabel(state.status).toUpperCase(), style: text.labelMedium?.copyWith(letterSpacing: 1)),
        const SizedBox(height: 4),
        Text(state.task.isEmpty ? 'No task right now. Start one on your computer.' : state.task, style: text.titleMedium?.copyWith(fontWeight: FontWeight.w600), maxLines: 2, overflow: TextOverflow.ellipsis),
      ],
    );
  }
}

class _LogRow extends StatelessWidget {
  const _LogRow({required this.entry});
  final RemoteLogEntry entry;

  @override
  Widget build(BuildContext context) {
    final icon = switch ((entry.kind, entry.outcome)) {
      ('action', 'running') => Icons.more_horiz,
      ('action', 'done') => Icons.check,
      ('action', 'declined' || 'skipped') => Icons.block,
      ('action', 'failed') => Icons.close,
      ('user', _) => Icons.person_outline,
      ('reply', _) => Icons.chat_bubble_outline,
      ('problem', _) => Icons.error_outline,
      _ => Icons.notes,
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Icon(icon, size: 18), const SizedBox(width: 12), Expanded(child: Text(entry.text))]),
    );
  }
}

/// The card the agent is waiting on, with the same choices as on the computer. Reading it (touching
/// the text box) holds a countdown, as Wait does on the computer.
class CardPanel extends StatefulWidget {
  const CardPanel({super.key, required this.card, required this.link});
  final RemoteCard card;
  final RemoteLink link;

  @override
  State<CardPanel> createState() => _CardPanelState();
}

class _CardPanelState extends State<CardPanel> {
  final _reply = TextEditingController();
  Timer? _tick;
  bool _isHeld = false;

  @override
  void initState() {
    super.initState();
    if (widget.card.autoApproveAt != null) _tick = Timer.periodic(const Duration(milliseconds: 250), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _tick?.cancel();
    _reply.dispose();
    super.dispose();
  }

  void _hold() {
    if (_isHeld) return;
    _isHeld = true;
    _tick?.cancel();
    unawaited(widget.link.hold(widget.card));
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final card = widget.card;
    final text = Theme.of(context).textTheme;
    final secondsLeft = card.autoApproveAt == null || _isHeld ? null : ((card.autoApproveAt! - DateTime.now().millisecondsSinceEpoch) / 1000).ceil();
    final heading = switch (card.mode) {
      'question' => 'Ghostpointer has a question',
      'confirm' => "Check this before it's sent",
      'paused' => 'Paused',
      _ => 'Waiting for your OK',
    };
    final canType = card.mode == 'question' || card.mode == 'paused';
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('$heading · Step ${card.step}', style: text.labelMedium),
            const SizedBox(height: 8),
            Text(card.action, style: text.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
            if (card.details != null) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(border: Border.all(color: Theme.of(context).colorScheme.outline), borderRadius: BorderRadius.circular(10)),
                child: SelectableText(card.details!, style: const TextStyle(fontFamily: 'Menlo', fontSize: 13)),
              ),
            ],
            if (secondsLeft != null && secondsLeft > 0) ...[
              const SizedBox(height: 12),
              Row(children: [Expanded(child: Text('Approves itself in ${secondsLeft}s')), TextButton(onPressed: _hold, child: const Text('Wait'))]),
            ],
            if (card.choices.isNotEmpty) ...[
              const SizedBox(height: 12),
              ...card.choices.map((choice) => Padding(padding: const EdgeInsets.only(bottom: 8), child: OutlinedButton(onPressed: () => widget.link.answer(card, 'allow-once', text: choice), child: Text(choice)))),
            ],
            if (canType) ...[
              const SizedBox(height: 12),
              TextField(
                controller: _reply,
                onTap: _hold,
                minLines: 1,
                maxLines: 4,
                decoration: InputDecoration(labelText: card.mode == 'paused' ? 'Tell it what to change (optional)' : 'Your answer'),
              ),
              const SizedBox(height: 8),
              FilledButton(
                onPressed: () {
                  if (card.mode == 'question' && _reply.text.trim().isEmpty) return;
                  widget.link.answer(card, 'allow-once', text: _reply.text);
                },
                child: Text(card.mode == 'paused' ? 'Continue' : 'Send answer'),
              ),
            ],
            const SizedBox(height: 8),
            ...buttonsFor(card).where((button) => !(canType && button.answer == 'allow-once')).map(
              (button) => Padding(
                padding: const EdgeInsets.only(top: 8),
                child: button.isPrimary ? FilledButton(onPressed: () => widget.link.answer(card, button.answer), child: Text(button.label)) : OutlinedButton(onPressed: () => widget.link.answer(card, button.answer), child: Text(button.label)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Gone extends StatelessWidget {
  const _Gone({required this.model, required this.onLeave});
  final PhoneModel model;
  final VoidCallback onLeave;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Padding(
        padding: pagePadding,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(model.connection == Connection.unpaired ? 'This phone was unpaired.' : 'Signed out.', style: Theme.of(context).textTheme.titleLarge, textAlign: TextAlign.center),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: () async {
                if (model.connection == Connection.signedOut) await signOut();
                onLeave();
              },
              child: const Text('Pair again'),
            ),
          ],
        ),
      ),
    ),
  );
}
