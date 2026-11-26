import 'dart:async';

import 'package:flutter/material.dart';

import '../core/listen.dart';
import '../services/api.dart';
import '../services/listen_session.dart';
import '../services/storage.dart';
import '../ui/theme.dart';

/// Listen: this phone hears a conversation in the room and answers the questions in it, from your
/// documents and notes. Text only. Stops when you leave this screen or the app.
class ListenScreen extends StatefulWidget {
  const ListenScreen({super.key, required this.api});
  final Api api;

  @override
  State<ListenScreen> createState() => _ListenScreenState();
}

class _ListenScreenState extends State<ListenScreen> with WidgetsBindingObserver {
  late final ListenSession _session = ListenSession(widget.api);
  late final _context = TextEditingController();
  bool? _hasAccepted;
  Timer? _clock;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    hasAcceptedListenNotice().then((accepted) => mounted ? setState(() => _hasAccepted = accepted) : null);
    _session.loadDocuments();
    _clock = Timer.periodic(const Duration(seconds: 1), (_) => _session.view.value.status == 'listening' ? setState(() {}) : null);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Never listens in the background: leaving the app stops it.
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) _session.stop();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _clock?.cancel();
    _context.dispose();
    _session.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Listen')),
      body: SafeArea(
        child: ValueListenableBuilder<ListenView>(
          valueListenable: _session.view,
          builder: (context, view, _) {
            if (_hasAccepted == null) return const Center(child: CircularProgressIndicator());
            if (_hasAccepted == false) {
              return _Notice(
                onAccept: () async {
                  await acceptListenNotice();
                  setState(() => _hasAccepted = true);
                },
              );
            }
            final isListening = view.status == 'listening';
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
                  child: Row(
                    children: [
                      Icon(isListening ? Icons.circle : Icons.circle_outlined, size: 10),
                      const SizedBox(width: 8),
                      Expanded(child: Text(isListening ? 'Listening · ${_elapsed(view.startedAt)}' : view.status == 'starting' ? 'Starting…' : 'Not listening', style: text.titleSmall)),
                      if (isListening) TextButton(onPressed: view.lines.isEmpty ? null : _session.answerNow, child: const Text('Answer now')),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Expanded(
                  child: ListView(
                    padding: pagePadding,
                    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                    children: [
                      if (view.problem != null) ...[Text(view.problem!, style: const TextStyle(fontWeight: FontWeight.w600)), const SizedBox(height: 12)],
                      for (final answer in view.answers) _AnswerCard(answer: answer),
                      if (isListening) ...[
                        if (view.answers.isNotEmpty) const SizedBox(height: 8),
                        Text('Heard', style: text.titleSmall),
                        const SizedBox(height: 4),
                        if (view.lines.isEmpty) Text('Nothing yet. Questions are answered by themselves; tap Answer now for anything else.', style: text.bodySmall),
                        for (final line in view.lines.reversed.take(30))
                          Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Text(line.text, style: line.isFinal ? text.bodyMedium : text.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.outline))),
                      ] else ...[
                        TextField(
                          controller: _context,
                          minLines: 2,
                          maxLines: 5,
                          onChanged: _session.setContext,
                          decoration: const InputDecoration(labelText: 'Notes for the answers (optional)', hintText: 'e.g. Interview for a backend role at Acme; I have 5 years of Go.'),
                        ),
                        const SizedBox(height: 16),
                        Text('Answer from', style: text.titleSmall),
                        if (view.documents == null) const LinearProgressIndicator(),
                        if (view.documents?.isEmpty ?? false) Text('No documents. Add them in Listen on your computer.', style: text.bodySmall),
                        for (final document in view.documents ?? const <ListenDocument>[])
                          CheckboxListTile(
                            contentPadding: EdgeInsets.zero,
                            value: view.selectedDocumentIds.contains(document.id),
                            onChanged: (_) => _session.toggleDocument(document.id),
                            title: Text(document.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                          ),
                      ],
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                  child: isListening || view.status == 'starting'
                      ? OutlinedButton.icon(onPressed: _session.stop, icon: const Icon(Icons.stop), label: const Text('Stop listening'))
                      : FilledButton.icon(onPressed: _session.start, icon: const Icon(Icons.hearing), label: const Text('Start listening')),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

String _elapsed(DateTime? startedAt) {
  if (startedAt == null) return '0:00';
  final seconds = DateTime.now().difference(startedAt).inSeconds;
  return '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
}

class _AnswerCard extends StatelessWidget {
  const _AnswerCard({required this.answer});
  final ListenAnswer answer;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(answer.question, style: text.labelMedium, maxLines: 3, overflow: TextOverflow.ellipsis),
              const SizedBox(height: 8),
              if (answer.text.isEmpty && answer.status == 'streaming') const LinearProgressIndicator() else SelectableText(answer.text, style: text.bodyLarge),
              if (answer.status == 'stopped') Padding(padding: const EdgeInsets.only(top: 6), child: Text('Stopped for a newer question', style: text.bodySmall)),
            ],
          ),
        ),
      ),
    );
  }
}

/// The same notice as on the computer, before the first time.
class _Notice extends StatelessWidget {
  const _Notice({required this.onAccept});
  final VoidCallback onAccept;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return ListView(
      padding: pagePadding,
      children: [
        Text('Before you start', style: text.titleLarge),
        const SizedBox(height: 12),
        Text(
          "Listen transcribes everyone this phone's microphone hears. In many places, including several US states and the EU, you need the other people's consent to record or transcribe them. Make sure you have it.",
          style: text.bodyLarge,
        ),
        const SizedBox(height: 12),
        Text('Their audio is never saved, and the transcript is only kept while Listen is running. It only listens while this screen is open.', style: text.bodyMedium),
        const SizedBox(height: 24),
        FilledButton(onPressed: onAccept, child: const Text('I understand')),
      ],
    );
  }
}
