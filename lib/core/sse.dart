/// Incremental Server-Sent Events parser, the same as the desktop's core/sse-parser.ts.
/// A reducer: feed decoded text in any chunking, get complete events out.
library;

class SseMessage {
  const SseMessage(this.event, this.data);
  final String event;
  final String data;
}

class SseStep {
  const SseStep(this.buffer, this.messages);
  final String buffer;
  final List<SseMessage> messages;
}

SseMessage? _parseBlock(String block) {
  final lines = block.split('\n').where((line) => line.isNotEmpty && !line.startsWith(':')).toList();
  List<String> values(String field) => lines.where((line) => line.startsWith('$field:')).map((line) => line.substring(field.length + 1).replaceFirst(RegExp(r'^ '), '')).toList();
  final data = values('data');
  if (data.isEmpty) return null;
  final events = values('event');
  return SseMessage(events.isEmpty ? 'message' : events.last, data.join('\n'));
}

SseStep advanceSse(String buffer, String decodedText) {
  final raw = buffer + decodedText;
  // A trailing "\r" may be the first half of a "\r\n" split across chunks: keep it for next time.
  final endsWithCarriageReturn = raw.endsWith('\r');
  final blocks = (endsWithCarriageReturn ? raw.substring(0, raw.length - 1) : raw).replaceAll(RegExp(r'\r\n?'), '\n').split('\n\n');
  final incomplete = blocks.removeLast() + (endsWithCarriageReturn ? '\r' : '');
  return SseStep(incomplete, blocks.map(_parseBlock).whereType<SseMessage>().toList());
}
