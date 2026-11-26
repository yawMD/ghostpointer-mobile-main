/// The phone's side of the Remote protocol (docs/remote-protocol.md), mirroring the desktop's
/// frontend/src/core/remote.ts: the pairing link in the QR code, the desktop's state messages, and
/// the commands this phone sends back. Pure: data in, data out.
library;

import 'dart:convert';
import 'dart:typed_data';

const remoteProtocolVersion = 1;

// ---------------------------------------------------------------- pairing link

/// What the desktop's QR code holds.
class PairingInvite {
  const PairingInvite({required this.server, required this.code, required this.desktopId, required this.desktopPublicKey, required this.desktopName, required this.secret});
  final String server;
  final String code;
  final String desktopId;
  final String desktopPublicKey;
  final String desktopName;
  final String secret;
}

final _keyPattern = RegExp(r'^[A-Za-z0-9_-]{43}$');
final _uuidPattern = RegExp(r'^[0-9a-f-]{36}$', caseSensitive: false);
final _secretPattern = RegExp(r'^[A-Za-z0-9_-]{22}$');
final _codePattern = RegExp(r'^[0-9A-Z]{10}$');

/// The invite in a scanned or pasted "ghostpointer://pair?..." link, or null if it isn't one.
/// The server must be https, except a development server on this machine or the local network.
PairingInvite? parsePairingLink(String text) {
  final uri = Uri.tryParse(text.trim());
  if (uri == null || uri.scheme != 'ghostpointer' || uri.host != 'pair') return null;
  final query = uri.queryParameters;
  if (query['v'] != '$remoteProtocolVersion') return null;
  final server = Uri.tryParse(query['server'] ?? '');
  final code = query['code'] ?? '';
  final desktopId = query['desktop'] ?? '';
  final key = query['key'] ?? '';
  final secret = query['secret'] ?? '';
  final name = (query['name'] ?? '').trim();
  if (server == null || !_isAllowedServer(server)) return null;
  if (!_codePattern.hasMatch(code) || !_uuidPattern.hasMatch(desktopId) || !_keyPattern.hasMatch(key) || !_secretPattern.hasMatch(secret)) return null;
  final serverText = server.toString().replaceAll(RegExp(r'/+$'), '');
  return PairingInvite(server: serverText, code: code, desktopId: desktopId, desktopPublicKey: key, desktopName: name.isEmpty ? 'Your computer' : name, secret: secret);
}

bool _isAllowedServer(Uri server) {
  if (server.scheme == 'https') return server.host.isNotEmpty;
  if (server.scheme != 'http') return false;
  final host = server.host;
  return host == '127.0.0.1' || host == 'localhost' || host == '10.0.2.2' || RegExp(r'^(192\.168|10)\.\d{1,3}\.\d{1,3}(\.\d{1,3})?$').hasMatch(host);
}

// ---------------------------------------------------------------- desktop → phone

class RemoteCard {
  const RemoteCard({required this.id, required this.mode, required this.kind, required this.step, required this.action, this.details, this.choices = const [], this.mightSubmit = false, this.autoApproveAt});
  final String id;

  /// approve · question · confirm · paused
  final String mode;
  final String kind;
  final int step;
  final String action;
  final String? details;
  final List<String> choices;
  final bool mightSubmit;

  /// Counting down on the desktop: approves itself then (epoch milliseconds).
  final int? autoApproveAt;
}

class RemoteLogEntry {
  const RemoteLogEntry({required this.id, required this.kind, required this.text, this.outcome});
  final String id;
  final String kind;
  final String text;
  final String? outcome;
}

class RemoteState {
  const RemoteState({
    required this.id,
    required this.sentAt,
    required this.seq,
    required this.desktopName,
    required this.status,
    required this.task,
    required this.card,
    required this.log,
    required this.isAutoApproveOn,
    this.canFollowUp = false,
    this.runId = '',
  });
  final String id;
  final int sentAt;
  final int seq;
  final String desktopName;

  /// idle · starting · thinking · waiting-for-you · acting · done · stopped · failed
  final String status;
  final String task;
  final RemoteCard? card;
  final List<RemoteLogEntry> log;
  final bool isAutoApproveOn;

  /// The task ended and can be continued with a follow-up.
  final bool canFollowUp;

  /// The task's first step: a new task, a new slideshow.
  final String runId;

  bool get isRunning => const {'starting', 'thinking', 'waiting-for-you', 'acting'}.contains(status);
}

const _modes = {'approve', 'question', 'confirm', 'paused'};
const _statuses = {'idle', 'starting', 'thinking', 'waiting-for-you', 'acting', 'done', 'stopped', 'failed'};

String? _string(Object? value, [int maximum = 20000]) => value is String && value.length <= maximum ? value : null;

RemoteCard? _parseCard(Object? value) {
  if (value is! Map) return null;
  final id = _string(value['id'], 64);
  final mode = _string(value['mode']);
  final action = _string(value['action'], 2000);
  final step = value['step'];
  if (id == null || mode == null || !_modes.contains(mode) || action == null || step is! int) return null;
  final choices = value['choices'];
  final autoApproveAt = value['autoApproveAt'];
  return RemoteCard(
    id: id,
    mode: mode,
    kind: _string(value['kind']) ?? 'computer',
    step: step,
    action: action,
    details: _string(value['details']),
    choices: choices is List ? choices.whereType<String>().take(6).toList() : const [],
    mightSubmit: value['mightSubmit'] == true,
    autoApproveAt: autoApproveAt is int ? autoApproveAt : null,
  );
}

/// A state message the desktop sealed, once opened; null if it isn't one.
RemoteState? parseRemoteState(String plaintext) {
  Object? value;
  try {
    value = jsonDecode(plaintext);
  } catch (_) {
    return null;
  }
  if (value is! Map || value['type'] != 'state' || value['v'] != remoteProtocolVersion) return null;
  final id = _string(value['id'], 64);
  final sentAt = value['sentAt'];
  final seq = value['seq'];
  final status = _string(value['status']);
  if (id == null || sentAt is! int || seq is! int || status == null || !_statuses.contains(status)) return null;
  final log = value['log'];
  return RemoteState(
    id: id,
    sentAt: sentAt,
    seq: seq,
    desktopName: _string(value['desktopName'], 200) ?? 'Your computer',
    status: status,
    task: _string(value['task']) ?? '',
    card: _parseCard(value['card']),
    log: log is List
        ? log.whereType<Map>().map((entry) {
            final id = _string(entry['id'], 64);
            final kind = _string(entry['kind'], 20);
            final text = _string(entry['text']);
            return id == null || kind == null || text == null ? null : RemoteLogEntry(id: id, kind: kind, text: text, outcome: _string(entry['outcome'], 20));
          }).whereType<RemoteLogEntry>().toList()
        : const [],
    isAutoApproveOn: value['isAutoApproveOn'] == true,
    canFollowUp: value['canFollowUp'] == true,
    runId: _string(value['runId'], 64) ?? '',
  );
}

// ---------------------------------------------------------------- slideshow: screenshots and pointers

/// A screenshot the agent looked at, shrunk for the phone.
class RemoteFrame {
  const RemoteFrame({required this.id, required this.sentAt, required this.runId, required this.image, required this.width, required this.height});
  final String id;
  final int sentAt;
  final String runId;
  final Uint8List image;
  final int width;
  final int height;
}

/// Where the agent is about to act on the last screenshot (0–1 across and down), and what it does.
class RemotePointer {
  const RemotePointer({required this.id, required this.sentAt, required this.runId, required this.x, required this.y, required this.label});
  final String id;
  final int sentAt;
  final String runId;
  final double x;
  final double y;
  final String label;
}

double? _share(Object? value) => value is num && value.isFinite && value >= 0 && value <= 1 ? value.toDouble() : null;

/// Anything the desktop sends: a state, a frame or a pointer (null if it's none of them).
Object? parseDesktopMessage(String plaintext) {
  Object? value;
  try {
    value = jsonDecode(plaintext);
  } catch (_) {
    return null;
  }
  if (value is! Map || value['v'] != remoteProtocolVersion) return null;
  switch (value['type']) {
    case 'state':
      return parseRemoteState(plaintext);
    case 'frame':
      final id = _string(value['id'], 64), image = _string(value['jpegBase64'], 3000000), sentAt = value['sentAt'], width = value['width'], height = value['height'];
      if (id == null || image == null || sentAt is! int || width is! int || height is! int || width <= 0 || height <= 0) return null;
      try {
        return RemoteFrame(id: id, sentAt: sentAt, runId: _string(value['runId'], 64) ?? '', image: base64Decode(image), width: width, height: height);
      } catch (_) {
        return null;
      }
    case 'pointer':
      final id = _string(value['id'], 64), sentAt = value['sentAt'], x = _share(value['x']), y = _share(value['y']);
      if (id == null || sentAt is! int || x == null || y == null) return null;
      return RemotePointer(id: id, sentAt: sentAt, runId: _string(value['runId'], 64) ?? '', x: x, y: y, label: _string(value['label'], 300) ?? '');
    default:
      return null;
  }
}

// ---------------------------------------------------------------- phone → desktop

/// allow-once · allow-for-task · deny · stop
typedef Answer = String;

/// A command, wrapped with an id and time so the desktop can drop replays and stale ones.
String commandMessage({required String id, required int sentAt, required Map<String, Object> command}) =>
    jsonEncode({'v': remoteProtocolVersion, 'id': id, 'sentAt': sentAt, 'command': command});

Map<String, Object> helloCommand({String? proof}) => {'type': 'hello', 'proof': ?proof};
Map<String, Object> answerCommand(String cardId, Answer answer, {String? text}) => {
  'type': 'answer',
  'cardId': cardId,
  'answer': answer,
  if (text != null && text.trim().isNotEmpty) 'text': text.trim(),
};
Map<String, Object> holdCommand(String cardId) => {'type': 'hold', 'cardId': cardId};
Map<String, Object> stopCommand() => {'type': 'stop'};

/// Typed to the agent: read at its next step while it works, or continues a finished task.
Map<String, Object> messageCommand(String text) => {'type': 'message', 'text': text.trim()};

/// Where the message box shows, and what it says: null when there's nothing to send a message to,
/// or when the card showing has its own answer box (a question, or paused).
String? composerHint(RemoteState state, RemoteCard? card) {
  if (card != null && (card.mode == 'question' || card.mode == 'paused')) return null;
  if (state.isRunning) return 'Message the agent';
  return state.canFollowUp ? 'Follow up on this task' : null;
}

// ---------------------------------------------------------------- what a card offers

class CardButton {
  const CardButton(this.label, this.answer, {this.isPrimary = false});
  final String label;
  final Answer answer;
  final bool isPrimary;
}

/// The buttons a card shows: the same choices and words as the desktop's card.
List<CardButton> buttonsFor(RemoteCard card) => switch (card.mode) {
  'confirm' => const [CardButton('Yes, do it', 'allow-once', isPrimary: true), CardButton("Don't", 'deny')],
  'question' => const [CardButton('Skip', 'deny')],
  'paused' => const [CardButton('Continue', 'allow-once', isPrimary: true)],
  _ => [
    const CardButton('Allow', 'allow-once', isPrimary: true),
    if (!card.mightSubmit) CardButton(card.kind == 'computer' ? 'Allow mouse & keyboard for this task' : 'Always allow this for this task', 'allow-for-task'),
    const CardButton("Don't", 'deny'),
  ],
};

/// Status in plain words.
String statusLabel(String status) => switch (status) {
  'starting' => 'Starting',
  'thinking' => 'Thinking',
  'waiting-for-you' => 'Waiting for you',
  'acting' => 'Working',
  'done' => 'Done',
  'stopped' => 'Stopped',
  'failed' => "Couldn't finish",
  _ => 'Idle',
};
