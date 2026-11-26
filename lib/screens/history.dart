import 'package:flutter/material.dart';

import '../core/history.dart';
import '../core/phone_model.dart';
import '../services/api.dart';
import '../services/remote_link.dart';
import '../ui/theme.dart';

/// Earlier agent tasks (the desktop's Chats): open one to see what it did and continue it.
class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key, required this.link});
  final RemoteLink link;

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  late Future<List<AgentChat>> _chats = widget.link.api.agentChats();

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Earlier tasks')),
    body: RefreshIndicator(
      onRefresh: () async {
        final next = widget.link.api.agentChats();
        setState(() => _chats = next);
        await next;
      },
      child: FutureBuilder<List<AgentChat>>(
        future: _chats,
        builder: (context, snapshot) {
          if (snapshot.hasError) return ListView(padding: pagePadding, children: [Text(snapshot.error is ApiError ? '${snapshot.error}' : "Couldn't load your tasks.")]);
          final chats = snapshot.data;
          if (chats == null) return const Center(child: CircularProgressIndicator());
          if (chats.isEmpty) return ListView(padding: pagePadding, children: const [Text('No agent tasks yet. Finished tasks show up here, the same as in Chats on your computer.')]);
          return ListView.separated(
            padding: pagePadding,
            itemCount: chats.length,
            separatorBuilder: (_, _) => const Divider(height: 1),
            itemBuilder: (context, index) {
              final chat = chats[index];
              return ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(chat.title, maxLines: 2, overflow: TextOverflow.ellipsis),
                subtitle: chat.updatedAt == null ? null : Text(_when(chat.updatedAt!)),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => AgentChatScreen(link: widget.link, chatId: chat.id))),
              );
            },
          );
        },
      ),
    ),
  );
}

String _when(DateTime time) {
  final local = time.toLocal();
  final now = DateTime.now();
  final clock = '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
  if (local.year == now.year && local.month == now.month && local.day == now.day) return 'Today $clock';
  return '${local.day}/${local.month}/${local.year} $clock';
}

/// One earlier task: what was asked, every step with the screens after them, the reply, and a box
/// to continue it on the computer.
class AgentChatScreen extends StatefulWidget {
  const AgentChatScreen({super.key, required this.link, required this.chatId});
  final RemoteLink link;
  final String chatId;

  @override
  State<AgentChatScreen> createState() => _AgentChatScreenState();
}

class _AgentChatScreenState extends State<AgentChatScreen> {
  late final Future<HistoryChat?> _chat = widget.link.api.conversation(widget.chatId).then(parseHistoryChat);
  final _text = TextEditingController();
  bool _isSending = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _continue() async {
    final text = _text.text.trim();
    if (text.isEmpty || _isSending) return;
    setState(() => _isSending = true);
    await widget.link.continueTask(widget.chatId, text);
    if (!mounted) return;
    setState(() => _isSending = false);
    if (widget.link.model.value.problem == null) Navigator.of(context).popUntil((route) => route.isFirst);
  }

  void _openShots(List<HistoryScreenshot> shots, HistoryScreenshot shot) => Navigator.of(context).push(
    MaterialPageRoute(builder: (_) => _ShotsScreen(api: widget.link.api, shots: shots, initialIndex: shots.indexOf(shot))),
  );

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Task')),
      body: FutureBuilder<HistoryChat?>(
        future: _chat,
        builder: (context, snapshot) {
          if (snapshot.hasError) return Padding(padding: pagePadding, child: Text(snapshot.error is ApiError ? '${snapshot.error}' : "Couldn't load this task."));
          if (snapshot.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
          final chat = snapshot.data;
          if (chat == null) return const Padding(padding: pagePadding, child: Text("Couldn't read this task."));
          final shots = chat.allScreenshots;
          return ListView(
            padding: pagePadding,
            children: [
              Text(chat.title, style: text.titleLarge),
              if (shots.isNotEmpty) ...[
                const SizedBox(height: 12),
                SizedBox(
                  height: 110,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: shots.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (context, index) => _Thumb(api: widget.link.api, shot: shots[index], onTap: () => _openShots(shots, shots[index])),
                  ),
                ),
              ],
              for (final entry in chat.entries) ...[
                const SizedBox(height: 16),
                if (entry.isUser)
                  Align(
                    alignment: Alignment.centerRight,
                    child: Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(color: Theme.of(context).colorScheme.surfaceContainerHighest, borderRadius: BorderRadius.circular(14)),
                      child: Text(entry.text),
                    ),
                  )
                else ...[
                  if (entry.isRun) Text(runStatusLabel(entry.status).toUpperCase(), style: text.labelMedium?.copyWith(letterSpacing: 1)),
                  for (final (index, step) in entry.steps.indexed) ...[
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [Icon(_stepIcon(step), size: 18), const SizedBox(width: 10), Expanded(child: Text(step.text))],
                      ),
                    ),
                    for (final shot in entry.screenshotsAfter(index))
                      Padding(padding: const EdgeInsets.only(left: 28, bottom: 8), child: _Thumb(api: widget.link.api, shot: shot, onTap: () => _openShots(shots, shot), width: 220)),
                  ],
                  if (entry.text.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text(entry.text, style: text.bodyLarge)),
                ],
              ],
              const SizedBox(height: 80),
            ],
          );
        },
      ),
      bottomNavigationBar: ValueListenableBuilder<PhoneModel>(
        valueListenable: widget.link.model,
        builder: (context, model, _) {
          final isBusy = model.state?.isRunning ?? false;
          return SafeArea(
            child: Padding(
              padding: EdgeInsets.fromLTRB(20, 8, 20, 12 + MediaQuery.viewInsetsOf(context).bottom),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (model.problem != null) Padding(padding: const EdgeInsets.only(bottom: 6), child: Text(model.problem!, style: const TextStyle(fontWeight: FontWeight.w600))),
                  TextField(
                    controller: _text,
                    enabled: !isBusy,
                    minLines: 1,
                    maxLines: 5,
                    textCapitalization: TextCapitalization.sentences,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _continue(),
                    decoration: InputDecoration(
                      hintText: isBusy ? 'The agent is busy with another task' : 'Continue the task',
                      suffixIcon: IconButton(
                        tooltip: 'Continue',
                        onPressed: isBusy || _isSending ? null : _continue,
                        icon: _isSending ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.arrow_upward),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

IconData _stepIcon(HistoryStep step) => switch ((step.kind, step.outcome)) {
  ('action', 'done') => Icons.check,
  ('action', 'declined' || 'skipped') => Icons.block,
  ('action', 'failed') => Icons.close,
  ('user', _) => Icons.person_outline,
  ('problem', _) => Icons.error_outline,
  _ => Icons.notes,
};

class _Thumb extends StatelessWidget {
  const _Thumb({required this.api, required this.shot, required this.onTap, this.width});
  final Api api;
  final HistoryScreenshot shot;
  final VoidCallback onTap;
  final double? width;

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    child: ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: SizedBox(
        width: width,
        child: AspectRatio(
          aspectRatio: shot.width / shot.height,
          child: Image.network(
            api.attachmentUrl(shot.attachmentId),
            headers: api.authorization,
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => const ColoredBox(color: Color(0x11000000), child: Center(child: Icon(Icons.image_not_supported_outlined))),
          ),
        ),
      ),
    ),
  );
}

/// The task's step screenshots, full width: swipe through them.
class _ShotsScreen extends StatelessWidget {
  const _ShotsScreen({required this.api, required this.shots, required this.initialIndex});
  final Api api;
  final List<HistoryScreenshot> shots;
  final int initialIndex;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text('${shots.length} screenshots')),
    body: PageView.builder(
      controller: PageController(initialPage: initialIndex < 0 ? 0 : initialIndex),
      itemCount: shots.length,
      itemBuilder: (context, index) => InteractiveViewer(
        maxScale: 4,
        child: Center(child: Image.network(api.attachmentUrl(shots[index].attachmentId), headers: api.authorization, fit: BoxFit.contain)),
      ),
    ),
  );
}
