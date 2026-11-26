/// Development: plays the phone against a running backend with the app's real protocol code
/// (no Flutter UI). `dart run tool/remote_smoke.dart "<pairing link>" <token>`: pairs, proves the
/// pairing, waits for the desktop's card and approves it.
library;

import 'dart:async';
import 'dart:io';

import 'package:ghostpointer_mobile/core/protocol.dart';
import 'package:ghostpointer_mobile/core/sealed_box.dart';
import 'package:ghostpointer_mobile/services/api.dart';

Future<void> main(List<String> arguments) async {
  final invite = parsePairingLink(arguments[0]);
  if (invite == null) throw StateError('not a pairing link');
  final api = Api(server: invite.server, token: arguments[1]);
  final keys = await newKeyPair();
  final phoneId = await api.registerPhone('Smoke phone', keys.publicKey);
  final desktop = await api.claimPairing(invite.code, phoneId);
  if (desktop.id != invite.desktopId || desktop.publicKey != invite.desktopPublicKey) throw StateError('server answer does not match the QR');
  stdout.writeln('phone: paired with ${invite.desktopName}');
  var count = 0;
  Future<void> send(Map<String, Object> command) async => api.send(
    from: phoneId,
    to: invite.desktopId,
    sealed: await sealFresh(plaintext: commandMessage(id: 'smoke-${DateTime.now().microsecondsSinceEpoch}-${count++}', sentAt: DateTime.now().millisecondsSinceEpoch, seq: DateTime.now().microsecondsSinceEpoch + count, command: command), sender: keys, recipientPublicKey: invite.desktopPublicKey),
  );
  await send(helloCommand(proof: await pairingProof(invite.secret, keys.publicKey)));
  await for (final (event, data) in api.stream(phoneId).timeout(const Duration(seconds: 30))) {
    if (event != 'message') continue;
    await api.acknowledge(phoneId, [data['id'] as String]);
    final text = await open(SealedBox.fromJson(data['sealed'])!, keys, invite.desktopPublicKey);
    final message = text == null ? null : parseDesktopMessage(text);
    if (message is RemoteFrame) stdout.writeln('phone: frame ${message.width}×${message.height}, ${message.image.length ~/ 1024} KB');
    if (message is RemotePointer) stdout.writeln('phone: pointer at ${message.x}, ${message.y}: ${message.label}');
    final state = message is RemoteState ? message : null;
    if (state == null) continue;
    stdout.writeln('phone: state ${state.status} card ${state.card?.action}');
    final card = state.card;
    if (card != null) {
      await send(answerCommand(card.id, 'allow-once'));
      stdout.writeln('PHONE APPROVED ${card.id}');
      api.close();
      exit(0);
    }
  }
}
