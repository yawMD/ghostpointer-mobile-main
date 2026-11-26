/// Agent tasks saved in Chats (GET /v1/conversations/:id), read for the phone's History.
/// The same data as the desktop's Chats page: the user's text, the agent's reply, its steps and
/// up to 12 step screenshots per run (stored on the server, like all of Chats).
library;

class HistoryStep {
  const HistoryStep({required this.kind, required this.text, this.outcome});

  /// action · note · problem · user
  final String kind;
  final String text;
  final String? outcome;
}

class HistoryScreenshot {
  const HistoryScreenshot({required this.attachmentId, required this.stepIndex, required this.width, required this.height});
  final String attachmentId;

  /// The step it shows the screen after (null: after the last one).
  final int? stepIndex;
  final int width;
  final int height;
}

/// One thing in the chat: what the user asked, or an agent run (its reply, steps and screenshots).
class HistoryEntry {
  const HistoryEntry({required this.isUser, required this.text, this.status, this.steps = const [], this.screenshots = const []});
  final bool isUser;
  final String text;

  /// An agent run: done · stopped · failed.
  final String? status;
  final List<HistoryStep> steps;
  final List<HistoryScreenshot> screenshots;

  bool get isRun => status != null;

  /// The screenshots taken after this step.
  List<HistoryScreenshot> screenshotsAfter(int stepIndex) => screenshots.where((shot) => shot.stepIndex == stepIndex).toList();
}

class HistoryChat {
  const HistoryChat({required this.id, required this.title, required this.entries});
  final String id;
  final String title;
  final List<HistoryEntry> entries;

  /// Every step screenshot in the chat, in order (for the slideshow).
  List<HistoryScreenshot> get allScreenshots => [for (final entry in entries) ...entry.screenshots];
}

String _text(Object? value) => value is String ? value : '';

HistoryChat? parseHistoryChat(Map<String, dynamic> body) {
  final id = body['id'];
  final messages = body['messages'];
  if (id is! String || messages is! List) return null;
  return HistoryChat(
    id: id,
    title: _text(body['title']).isEmpty ? 'Task' : _text(body['title']),
    entries: messages.whereType<Map>().map((message) {
      final run = message['agentRun'];
      final attachments = message['attachments'];
      final isRun = run is Map && run['steps'] is List;
      return HistoryEntry(
        isUser: message['role'] == 'user',
        text: _text(message['text']),
        status: isRun ? (_text(run['status']).isEmpty ? 'done' : _text(run['status'])) : null,
        steps: isRun
            ? (run['steps'] as List).whereType<Map>().map((step) => HistoryStep(kind: _text(step['kind']), text: _text(step['text']), outcome: step['outcome'] is String ? step['outcome'] as String : null)).toList()
            : const [],
        screenshots: attachments is List
            ? attachments
                  .whereType<Map>()
                  .where((attachment) => attachment['kind'] == 'agent-step' && attachment['id'] is String)
                  .map((attachment) => HistoryScreenshot(
                        attachmentId: attachment['id'] as String,
                        stepIndex: attachment['stepIndex'] is int ? attachment['stepIndex'] as int : null,
                        width: attachment['width'] is int ? attachment['width'] as int : 16,
                        height: attachment['height'] is int ? attachment['height'] as int : 10,
                      ))
                  .toList()
            : const [],
      );
    }).toList(),
  );
}

/// "done · stopped · failed" in plain words.
String runStatusLabel(String? status) => switch (status) {
  'stopped' => 'Stopped',
  'failed' => "Couldn't finish",
  _ => 'Done',
};
