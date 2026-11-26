/// Listen on the phone: its own microphone → speech-to-text (straight to AssemblyAI with a
/// short-lived token from our server) → the live transcript → answers from the user's documents.
/// Nothing is stored: the transcript lives in memory while it listens. Only while the app is open.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:record/record.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../core/listen.dart';
import 'api.dart';
import 'remote_link.dart';

/// 100 ms of 16 kHz 16-bit mono.
const _frameBytes = 3200;
const _contextCharacters = 6000;

class ListenView {
  const ListenView({this.status = 'idle', this.problem, this.startedAt, this.lines = const [], this.answers = const [], this.documents, this.selectedDocumentIds = const {}, this.context = ''});

  /// idle · starting · listening
  final String status;
  final String? problem;
  final DateTime? startedAt;
  final List<ListenLine> lines;
  final List<ListenAnswer> answers;
  final List<ListenDocument>? documents;
  final Set<String> selectedDocumentIds;
  final String context;

  ListenView copyWith({String? status, String? problem, bool clearProblem = false, DateTime? startedAt, List<ListenLine>? lines, List<ListenAnswer>? answers, List<ListenDocument>? documents, Set<String>? selectedDocumentIds, String? context}) => ListenView(
    status: status ?? this.status,
    problem: clearProblem ? null : (problem ?? this.problem),
    startedAt: startedAt ?? (status == 'idle' ? null : this.startedAt),
    lines: lines ?? this.lines,
    answers: answers ?? this.answers,
    documents: documents ?? this.documents,
    selectedDocumentIds: selectedDocumentIds ?? this.selectedDocumentIds,
    context: context ?? this.context,
  );
}

class ListenSession {
  ListenSession(this._api);
  final Api _api;
  final view = ValueNotifier(const ListenView());
  final _recorder = AudioRecorder();
  WebSocketChannel? _socket;
  StreamSubscription<Uint8List>? _microphone;
  StreamSubscription<dynamic>? _messages;
  StreamSubscription<String>? _answering;
  Uint8List _carried = Uint8List(0);

  void _set(ListenView next) => view.value = next;

  Future<void> loadDocuments() async {
    try {
      final documents = await _api.listenDocuments();
      final isFirst = view.value.documents == null;
      final ids = documents.map((document) => document.id).toSet();
      // First time: use all of them; afterwards keep the choice (minus deleted ones).
      _set(view.value.copyWith(documents: documents, selectedDocumentIds: isFirst ? ids : view.value.selectedDocumentIds.intersection(ids)));
    } on ApiError catch (error) {
      _set(view.value.copyWith(documents: const [], problem: error.message));
    }
  }

  void toggleDocument(String id) {
    final selected = {...view.value.selectedDocumentIds};
    if (!selected.remove(id)) selected.add(id);
    _set(view.value.copyWith(selectedDocumentIds: selected));
  }

  void setContext(String text) => _set(view.value.copyWith(context: text));

  Future<void> start() async {
    if (view.value.status != 'idle') return;
    _set(view.value.copyWith(status: 'starting', clearProblem: true, lines: const []));
    try {
      if (!await _recorder.hasPermission()) throw const ApiError('Ghostpointer needs the microphone to listen. Allow it in Settings.');
      final url = await _api.listenTranscriptionUrl();
      final socket = WebSocketChannel.connect(url);
      await socket.ready;
      _socket = socket;
      _messages = socket.stream.listen(
        (message) => message is String ? _onTranscript(message) : null,
        onError: (_) => _fail('Lost the connection to speech-to-text.'),
        onDone: () {
          if (view.value.status == 'listening') _fail('Speech-to-text stopped.');
        },
      );
      final audio = await _recorder.startStream(const RecordConfig(encoder: AudioEncoder.pcm16bits, sampleRate: 16000, numChannels: 1, echoCancel: true, noiseSuppress: true));
      _carried = Uint8List(0);
      _microphone = audio.listen((chunk) {
        final step = splitFrames(_carried, chunk, _frameBytes);
        _carried = step.rest;
        for (final frame in step.frames) {
          _socket?.sink.add(frame);
        }
      });
      _set(view.value.copyWith(status: 'listening', startedAt: DateTime.now()));
    } on ApiError catch (error) {
      await _fail(error.message);
    } catch (_) {
      await _fail("Couldn't start listening. Check your connection.");
    }
  }

  void _onTranscript(String raw) {
    final turn = parseTurn(raw);
    if (turn == null || view.value.status != 'listening') return;
    final step = applyTurn(view.value.lines, turnOrder: turn.turnOrder, text: turn.text, isFinal: turn.isFinal, at: DateTime.now().millisecondsSinceEpoch);
    _set(view.value.copyWith(lines: step.lines));
    final finished = step.finished;
    if (finished != null && isLikelyQuestion(finished.text)) answer(finished.text, isAutomatic: true);
  }

  /// Answer now: the last thing heard (or a question typed in).
  void answerNow() {
    final last = view.value.lines.where((line) => line.text.isNotEmpty).lastOrNull;
    if (last != null) answer(last.text, isAutomatic: false);
  }

  void answer(String question, {required bool isAutomatic}) {
    unawaited(_answering?.cancel());
    final id = newId();
    _set(view.value.copyWith(answers: startAnswer(view.value.answers, ListenAnswer(id: id, question: question, text: '', status: 'streaming', isAutomatic: isAutomatic))));
    final current = view.value;
    final body = listenAnswerBody(documentIds: current.selectedDocumentIds.toList(), context: current.context, transcript: recentLines(current.lines, _contextCharacters), question: question);
    _answering = _api.listenAnswer(body).listen(
      (text) => _set(view.value.copyWith(answers: updateAnswer(view.value.answers, id, (answer) => answer.copyWith(text: answer.text + text)))),
      onError: (Object error) => _set(view.value.copyWith(
        answers: updateAnswer(view.value.answers, id, (answer) => answer.copyWith(status: 'failed', text: answer.text.isEmpty ? (error is ApiError ? error.message : "Couldn't get an answer. Try again.") : answer.text)),
      )),
      onDone: () => _set(view.value.copyWith(answers: updateAnswer(view.value.answers, id, (answer) => answer.status == 'streaming' ? answer.copyWith(status: 'done') : answer))),
      cancelOnError: true,
    );
  }

  Future<void> _fail(String message) async {
    await stop();
    _set(view.value.copyWith(problem: message));
  }

  /// Stops listening; the transcript is cleared (answers stay until the screen closes).
  Future<void> stop() async {
    await _microphone?.cancel();
    _microphone = null;
    if (await _recorder.isRecording()) await _recorder.stop();
    try {
      _socket?.sink.add(jsonEncode({'type': 'Terminate'}));
      await _socket?.sink.close();
    } catch (_) {}
    await _messages?.cancel();
    _socket = null;
    _messages = null;
    _set(view.value.copyWith(status: 'idle', lines: const []));
  }

  Future<void> dispose() async {
    await stop();
    await _answering?.cancel();
    await _recorder.dispose();
    view.dispose();
  }
}
