/// The live link to the paired desktop: keeps the stream open (reconnecting with back-off), opens
/// what the desktop sealed and feeds it to the pure phone model, and seals this phone's commands.
library;

import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../core/phone_model.dart';
import '../core/protocol.dart';
import '../core/sealed_box.dart';
import 'api.dart';
import 'storage.dart';

final _random = Random.secure();

/// A random version 4 UUID (message ids).
String newId() {
  final bytes = List<int>.generate(16, (_) => _random.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}

String deviceName() => Platform.isIOS ? 'iPhone' : Platform.isAndroid ? 'Android phone' : 'Phone';

class RemoteLink {
  RemoteLink({required this.session, required this.keyPair, required this.desktop}) : _api = Api(server: session.server, token: session.token);

  final Session session;
  final KeyPairStrings keyPair;
  final PairedDesktop desktop;
  final Api _api;
  final model = ValueNotifier(const PhoneModel());

  bool _isStopped = false;
  Completer<void>? _wake;

  void _dispatch(PhoneEvent event) => model.value = advancePhone(model.value, event);

  void start() => unawaited(_loop());

  /// The app came back to the front: reconnect now rather than after the back-off.
  void reconnectNow() => _wake?.complete();

  void dispose() {
    _isStopped = true;
    _wake?.complete();
    _api.close();
    model.dispose();
  }

  Future<void> _loop() async {
    var retry = const Duration(seconds: 1);
    while (!_isStopped) {
      try {
        await for (final (event, data) in _api.stream(desktop.phoneId)) {
          if (_isStopped) return;
          await _handle(event, data);
          retry = const Duration(seconds: 1);
        }
        if (!_isStopped) _dispatch(const Disconnected(null));
      } on ApiError catch (error) {
        if (error.isSignedOut) {
          _dispatch(const SignedOut());
          return;
        }
        if (error.message == 'This phone was unpaired.') {
          await _unpaired();
          return;
        }
        _dispatch(Disconnected(error.message));
      } catch (_) {
        _dispatch(const Disconnected('Connection lost. Reconnecting…'));
      }
      if (_isStopped || model.value.connection == Connection.unpaired) return;
      _wake = Completer<void>();
      await Future.any([Future<void>.delayed(retry), _wake!.future]);
      _wake = null;
      retry = Duration(seconds: min(retry.inSeconds * 2, 30));
    }
  }

  Future<void> _handle(String event, Map<String, dynamic> data) async {
    switch (event) {
      case 'ready':
        _dispatch(const Connected());
        await _send(helloCommand());
      case 'message':
        final id = data['id'];
        final sealed = SealedBox.fromJson(data['sealed']);
        if (id is! String) return;
        // Only the paired desktop's messages, sealed with the key from its QR code, are read.
        if (data['from'] == desktop.id && sealed != null) {
          final text = await open(sealed, keyPair, desktop.publicKey);
          switch (text == null ? null : parseDesktopMessage(text)) {
            case final RemoteState state:
              _dispatch(StateReceived(id, state));
            case final RemoteFrame frame:
              _dispatch(FrameReceived(id, frame));
            case final RemotePointer pointer:
              _dispatch(PointerReceived(id, pointer));
            case final RemoteScreens screens:
              _dispatch(ScreensReceived(screens.screens));
            case final RemoteNotice notice:
              _dispatch(NoticeReceived(id, notice));
          }
        }
        unawaited(_api.acknowledge(desktop.phoneId, [id]).catchError((_) {}));
      case 'unpaired':
        final deviceId = data['deviceId'];
        if (deviceId == desktop.id || deviceId == desktop.phoneId) await _unpaired();
    }
  }

  Future<void> _unpaired() async {
    await forgetPairedDesktop();
    _dispatch(const Unpaired());
    _isStopped = true;
  }

  Future<void> _send(Map<String, Object> command) async {
    final plaintext = commandMessage(id: newId(), sentAt: DateTime.now().millisecondsSinceEpoch, command: command);
    final sealed = await sealFresh(plaintext: plaintext, sender: keyPair, recipientPublicKey: desktop.publicKey);
    await _api.send(from: desktop.phoneId, to: desktop.id, sealed: sealed);
  }

  Future<void> _sendShowingProblems(Map<String, Object> command) async {
    try {
      await _send(command);
      _dispatch(const Problem(null));
    } on ApiError catch (error) {
      _dispatch(Problem(error.message));
    }
  }

  Future<void> answer(RemoteCard card, Answer answer, {String? text}) async {
    _dispatch(CardAnswered(card.id));
    await _sendShowingProblems(answerCommand(card.id, answer, text: text));
  }

  /// The user is reading the card here: the desktop stops its countdown.
  Future<void> hold(RemoteCard card) => _sendShowingProblems(holdCommand(card.id));

  Future<void> stopAgent() => _sendShowingProblems(stopCommand());

  Future<void> sendMessage(String text) => _sendShowingProblems(messageCommand(text));

  Future<void> startTask(String task, {required bool allowComputer, String? displayId}) => _sendShowingProblems(startCommand(task, allowComputer: allowComputer, displayId: displayId));
  Future<void> setAutoApprove(bool isOn) => _sendShowingProblems(setAutoApproveCommand(isOn));
  Future<void> setStudyMode(bool isOn) => _sendShowingProblems(setStudyModeCommand(isOn));
  Future<void> requestScreens() => _sendShowingProblems(listScreensCommand());
  Future<void> continueTask(String conversationId, String text) => _sendShowingProblems(continueCommand(conversationId, text));
  Future<void> runProcess(String processId, List<ProcessRow> rows, Map<String, String> secrets, {String? displayId}) =>
      _sendShowingProblems(runProcessCommand(processId, rows, secrets, displayId: displayId));
  void noticeShown() => _dispatch(const NoticeShown());

  /// Chats on the server (this phone's own sign-in): the same history as the desktop's Chats page.
  Api get api => _api;

  Future<void> unpair() async {
    try {
      await _api.unpair(desktop.id, desktop.phoneId);
    } on ApiError {
      // Forgotten here either way; the desktop drops it when it next lists its phones.
    }
    await _unpaired();
  }
}

/// Pairs this phone with the desktop whose QR code was scanned. The desktop's key comes from the QR
/// code, never the server; the first hello proves to the desktop that this phone scanned it.
Future<PairedDesktop> pairWith(PairingInvite invite, Session session) async {
  final keyPair = await loadOrCreateKeyPair();
  final api = Api(server: invite.server, token: session.token);
  try {
    final phoneId = await api.registerPhone(deviceName(), keyPair.publicKey);
    final desktop = await api.claimPairing(invite.code, phoneId);
    if (desktop.id != invite.desktopId || desktop.publicKey != invite.desktopPublicKey) {
      throw const ApiError("The server's answer doesn't match the code on your computer, so this phone wasn't paired.");
    }
    final paired = PairedDesktop(id: invite.desktopId, name: invite.desktopName, publicKey: invite.desktopPublicKey, phoneId: phoneId);
    await savePairedDesktop(paired);
    final hello = commandMessage(id: newId(), sentAt: DateTime.now().millisecondsSinceEpoch, command: helloCommand(proof: await pairingProof(invite.secret, keyPair.publicKey)));
    await api.send(from: phoneId, to: invite.desktopId, sealed: await sealFresh(plaintext: hello, sender: keyPair, recipientPublicKey: invite.desktopPublicKey));
    return paired;
  } finally {
    api.close();
  }
}
