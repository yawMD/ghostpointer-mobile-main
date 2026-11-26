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
    this.setup = const RemoteSetup(),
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

  /// What the New task and Watch me forms need.
  final RemoteSetup setup;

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
    setup: _parseSetup(value['setup']),
  );
}

// ---------------------------------------------------------------- what the desktop offers

class ProcessInput {
  const ProcessInput({required this.key, required this.label, required this.description, this.example, required this.isSecret});
  final String key;
  final String label;
  final String description;
  final String? example;
  final bool isSecret;
}

/// A Watch me process saved on the desktop.
class RemoteProcess {
  const RemoteProcess({required this.id, required this.name, required this.summary, required this.steps, required this.inputs});
  final String id;
  final String name;
  final String summary;
  final List<String> steps;
  final List<ProcessInput> inputs;

  List<ProcessInput> get ordinaryInputs => inputs.where((input) => !input.isSecret).toList();
  List<ProcessInput> get secretInputs => inputs.where((input) => input.isSecret).toList();
}

class RemoteSetup {
  const RemoteSetup({this.isComputerAvailable = false, this.isStudyModeOn = false, this.connectors = const [], this.canAskColleague = false, this.processes = const [], this.batchProcessId, this.batchStatuses = const {}});
  final bool isComputerAvailable;
  final bool isStudyModeOn;
  final List<String> connectors;
  final bool canAskColleague;
  final List<RemoteProcess> processes;

  /// A process running several times: its id, and each run's status (pending · running · done · failed · stopped).
  final String? batchProcessId;
  final Map<String, String> batchStatuses;
}

RemoteSetup _parseSetup(Object? value) {
  if (value is! Map) return const RemoteSetup();
  List<String> strings(Object? list) => list is List ? list.whereType<String>().toList() : const [];
  final processes = value['processes'];
  final batch = value['batch'];
  return RemoteSetup(
    isComputerAvailable: value['isComputerAvailable'] == true,
    isStudyModeOn: value['isStudyModeOn'] == true,
    connectors: strings(value['connectors']),
    canAskColleague: value['canAskColleague'] == true,
    processes: processes is List
        ? processes.whereType<Map>().map((process) {
            final id = _string(process['id'], 64), name = _string(process['name'], 200);
            if (id == null || name == null) return null;
            final inputs = process['inputs'];
            return RemoteProcess(
              id: id,
              name: name,
              summary: _string(process['summary']) ?? '',
              steps: strings(process['steps']),
              inputs: inputs is List
                  ? inputs.whereType<Map>().map((input) {
                      final key = _string(input['key'], 60), label = _string(input['label'], 200);
                      return key == null || label == null
                          ? null
                          : ProcessInput(key: key, label: label, description: _string(input['description']) ?? '', example: _string(input['example']), isSecret: input['isSecret'] == true);
                    }).whereType<ProcessInput>().toList()
                  : const [],
            );
          }).whereType<RemoteProcess>().toList()
        : const [],
    batchProcessId: batch is Map ? _string(batch['processId'], 64) : null,
    batchStatuses: batch is Map && batch['statuses'] is Map ? {for (final entry in (batch['statuses'] as Map).entries) if (entry.key is String && entry.value is String) entry.key as String: entry.value as String} : const {},
  );
}

/// A screen on the desktop to choose for a task.
class ScreenOption {
  const ScreenOption({required this.id, required this.title, required this.detail, this.thumbnail});
  final String id;
  final String title;
  final String detail;
  final Uint8List? thumbnail;
}

class RemoteScreens {
  const RemoteScreens(this.screens);
  final List<ScreenOption> screens;
}

/// Why something this phone asked for didn't happen.
class RemoteNotice {
  const RemoteNotice(this.id, this.text);
  final String id;
  final String text;
}

Uint8List? _dataUrlBytes(String? dataUrl) {
  if (dataUrl == null) return null;
  final comma = dataUrl.indexOf(',');
  if (!dataUrl.startsWith('data:image/') || comma < 0) return null;
  try {
    return base64Decode(dataUrl.substring(comma + 1));
  } catch (_) {
    return null;
  }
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
    case 'screens':
      final screens = value['screens'];
      if (screens is! List) return null;
      return RemoteScreens(
        screens.whereType<Map>().map((screen) {
          final id = _string(screen['id'], 20), title = _string(screen['title'], 200);
          return id == null || title == null ? null : ScreenOption(id: id, title: title, detail: _string(screen['detail'], 400) ?? '', thumbnail: _dataUrlBytes(_string(screen['thumbnailDataUrl'], 2000000)));
        }).whereType<ScreenOption>().toList(),
      );
    case 'notice':
      final id = _string(value['id'], 64), text = _string(value['text'], 2000);
      return id == null || text == null ? null : RemoteNotice(id, text);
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

/// A command, wrapped with an id, its time and this phone's rising counter (seq), so the desktop
/// drops replays (even after it restarts) and stale ones.
String commandMessage({required String id, required int sentAt, required int seq, required Map<String, Object> command}) =>
    jsonEncode({'v': remoteProtocolVersion, 'id': id, 'sentAt': sentAt, 'seq': seq, 'command': command});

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

Map<String, Object> startCommand(String task, {required bool allowComputer, String? displayId}) => {
  'type': 'start',
  'task': task.trim(),
  'allowComputer': allowComputer,
  'displayId': ?displayId,
};
Map<String, Object> setAutoApproveCommand(bool isOn) => {'type': 'set-auto-approve', 'isOn': isOn};
Map<String, Object> setStudyModeCommand(bool isOn) => {'type': 'set-study-mode', 'isOn': isOn};
Map<String, Object> listScreensCommand() => {'type': 'list-screens'};
Map<String, Object> continueCommand(String conversationId, String text) => {'type': 'continue', 'conversationId': conversationId, 'text': text.trim()};

/// One run of a process: the phone's row id and the values for its ordinary inputs.
class ProcessRow {
  const ProcessRow(this.id, this.values);
  final String id;
  final Map<String, String> values;
}

Map<String, Object> runProcessCommand(String processId, List<ProcessRow> rows, Map<String, String> secrets, {String? displayId}) => {
  'type': 'run-process',
  'processId': processId,
  'rows': [
    for (final row in rows) {'id': row.id, 'values': {for (final entry in row.values.entries) entry.key: entry.value.trim()}},
  ],
  'secrets': secrets,
  'displayId': ?displayId,
};

/// Why a task can't start yet (the desktop checks again), or null: the Agents window's rules.
String? newTaskProblem(RemoteState state, String task, {required bool allowComputer}) {
  if (state.isRunning) return 'The agent is working on a task. Stop it or wait for it to finish.';
  if (task.trim().isEmpty) return 'Type what the agent should do.';
  final setup = state.setup;
  final hasTools = setup.connectors.isNotEmpty || (allowComputer && setup.isComputerAvailable) || setup.canAskColleague;
  return hasTools ? null : 'Add a connector on your computer${setup.isComputerAvailable ? ', or let it use the mouse and keyboard' : ''} first.';
}

/// Why a process can't run with these details yet, or null. Rows with nothing filled in are skipped.
String? processRunProblem(RemoteProcess process, List<ProcessRow> rows, Map<String, String> secrets) {
  final ordinary = process.ordinaryInputs;
  if (process.secretInputs.any((input) => (secrets[input.key] ?? '').isEmpty)) return 'Fill in ${process.secretInputs.map((input) => input.label).join(', ')}.';
  if (ordinary.isEmpty) return null;
  final filled = rows.where((row) => ordinary.any((input) => (row.values[input.key] ?? '').trim().isNotEmpty)).toList();
  if (filled.isEmpty) return 'Fill in the details for at least one run.';
  for (final row in filled) {
    final missing = ordinary.where((input) => (row.values[input.key] ?? '').trim().isEmpty).map((input) => input.label).toList();
    if (missing.isNotEmpty) return 'Run ${rows.indexOf(row) + 1} needs ${missing.join(', ')}.';
  }
  return null;
}

/// The rows that have something filled in (empty ones are left out of the run).
List<ProcessRow> rowsToRun(RemoteProcess process, List<ProcessRow> rows) {
  final ordinary = process.ordinaryInputs;
  if (ordinary.isEmpty) return rows.isEmpty ? const [ProcessRow('row-1', {})] : [ProcessRow(rows.first.id, const {})];
  return rows.where((row) => ordinary.any((input) => (row.values[input.key] ?? '').trim().isNotEmpty)).toList();
}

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
