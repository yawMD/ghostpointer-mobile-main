/// Listen on the phone: the live transcript from the phone's own microphone, and answers. Pure.
/// Ported from the desktop's frontend/src/core/listen-session.ts. The phone's microphone hears
/// everyone in the room together, so lines aren't split into "you" and "them": every finished
/// question is answered.
library;

import 'dart:convert';
import 'dart:typed_data';

class ListenLine {
  const ListenLine({required this.turnOrder, required this.text, required this.isFinal, required this.startedAt});
  final int turnOrder;
  final String text;
  final bool isFinal;
  final int startedAt;
}

class ListenAnswer {
  const ListenAnswer({required this.id, required this.question, required this.text, required this.status, required this.isAutomatic});
  final String id;
  final String question;
  final String text;

  /// streaming · done · failed · stopped
  final String status;
  final bool isAutomatic;

  ListenAnswer copyWith({String? text, String? status}) => ListenAnswer(id: id, question: question, text: text ?? this.text, status: status ?? this.status, isAutomatic: isAutomatic);
}

const maximumLines = 200;
const answersKept = 12;

/// A turn from speech-to-text, applied: updated in place until it ends; never back to partial.
/// finished: the turn that just ended (to answer if it's a question).
({List<ListenLine> lines, ListenLine? finished}) applyTurn(List<ListenLine> lines, {required int turnOrder, required String text, required bool isFinal, required int at}) {
  final trimmed = text.trim();
  final existing = lines.where((line) => line.turnOrder == turnOrder).firstOrNull;
  if (existing != null && existing.isFinal && !isFinal) return (lines: lines, finished: null);
  if (existing == null && trimmed.isEmpty) return (lines: lines, finished: null);
  final updated = ListenLine(turnOrder: turnOrder, text: trimmed, isFinal: isFinal, startedAt: existing?.startedAt ?? at);
  final next = [...lines.where((line) => line != existing), updated]..sort((a, b) => a.startedAt.compareTo(b.startedAt));
  final kept = next.length > maximumLines ? next.sublist(next.length - maximumLines) : next;
  final justFinished = isFinal && !(existing?.isFinal ?? false) && trimmed.isNotEmpty;
  return (lines: kept, finished: justFinished ? updated : null);
}

final _questionOpeners = RegExp(
  r"^(so,?\s+|and,?\s+|okay,?\s+|ok,?\s+|alright,?\s+|great,?\s+)?(what|why|how|when|where|which|who|whom|whose|can|could|would|will|do|does|did|have|has|is|are|was|were|should|tell me|walk me through|describe|explain|talk me through|give me|share|help me understand)\b",
  caseSensitive: false,
);

/// A question or a request: a "?" at the end, or how the last sentence opens. At least 3 words.
bool isLikelyQuestion(String text) {
  final trimmed = text.trim();
  if (trimmed.split(RegExp(r'\s+')).length < 3) return false;
  if (RegExp(r'\?\s*$').hasMatch(trimmed)) return true;
  final sentences = trimmed.split(RegExp(r'(?<=[.!?])\s+'));
  return _questionOpeners.hasMatch(sentences.last);
}

/// The recent lines for the model, oldest first, under a character budget.
List<String> recentLines(List<ListenLine> lines, int maximumCharacters) {
  final picked = <String>[];
  var total = 0;
  for (final line in lines.reversed) {
    if (line.text.isEmpty) continue;
    if (total + line.text.length > maximumCharacters && picked.isNotEmpty) break;
    picked.insert(0, line.text.length > maximumCharacters ? line.text.substring(line.text.length - maximumCharacters) : line.text);
    total += line.text.length;
  }
  return picked;
}

/// What to send to /v1/listen/answer. Lines are sent as "them": the server answers questions
/// put to the user, and on the phone everything heard may be that.
Map<String, Object> listenAnswerBody({required List<String> documentIds, required String context, required List<String> transcript, required String question}) => {
  'documentIds': documentIds,
  'context': context,
  'transcript': [for (final text in transcript) {'speaker': 'them', 'text': text}],
  'question': question,
};

/// A newer question replaces an answer still being written; at most 12 are kept, newest first.
List<ListenAnswer> startAnswer(List<ListenAnswer> answers, ListenAnswer next) {
  final stopped = [for (final answer in answers) answer.status == 'streaming' ? answer.copyWith(status: 'stopped') : answer];
  final all = [next, ...stopped];
  return all.length > answersKept ? all.sublist(0, answersKept) : all;
}

List<ListenAnswer> updateAnswer(List<ListenAnswer> answers, String id, ListenAnswer Function(ListenAnswer) change) => [for (final answer in answers) answer.id == id ? change(answer) : answer];

/// A message from AssemblyAI's streaming socket: a turn (or null for anything else).
({int turnOrder, String text, bool isFinal})? parseTurn(String raw) {
  try {
    final message = jsonDecode(raw);
    if (message is! Map || message['type'] != 'Turn' || message['turn_order'] is! int) return null;
    return (turnOrder: message['turn_order'] as int, text: (message['transcript'] as String?) ?? '', isFinal: message['end_of_turn'] == true);
  } catch (_) {
    return null;
  }
}

/// Microphone chunks of any size → frames of exactly [frameBytes] (speech-to-text wants 50–1000 ms each).
({List<Uint8List> frames, Uint8List rest}) splitFrames(Uint8List carried, Uint8List chunk, int frameBytes) {
  final all = Uint8List(carried.length + chunk.length)
    ..setAll(0, carried)
    ..setAll(carried.length, chunk);
  final count = all.length ~/ frameBytes;
  return (frames: [for (var at = 0; at < count; at += 1) Uint8List.sublistView(all, at * frameBytes, (at + 1) * frameBytes)], rest: Uint8List.fromList(all.sublist(count * frameBytes)));
}
