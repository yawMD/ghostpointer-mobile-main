import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ghostpointer_mobile/core/phone_model.dart';
import 'package:ghostpointer_mobile/core/protocol.dart';
import 'package:ghostpointer_mobile/core/sse.dart';

const desktopKey = 'pOCSkrZRwni5dyxWn1-puxPZBrRqtoyd-dwrRAn4ogk';
const desktopId = '11111111-2222-3333-4444-555555555555';

String link({String server = 'https://api.ghostpointer.com', String code = '012Z0ZAHJY', String key = desktopKey, String secret = 'BQUFBQUFBQUFBQUFBQUFBQ'}) =>
    'ghostpointer://pair?${Uri(queryParameters: {'v': '1', 'server': server, 'code': code, 'desktop': desktopId, 'key': key, 'name': "Emma's Mac", 'secret': secret}).query}';

String stateJson({int sentAt = 1000, Map<String, Object?>? card, String status = 'waiting-for-you'}) => jsonEncode({
  'type': 'state',
  'v': 1,
  'id': 'state-0000001',
  'sentAt': sentAt,
  'seq': 1,
  'desktopName': 'MacBook',
  'status': status,
  'task': 'Send the invoice',
  'card': card,
  'log': [
    {'id': '1', 'kind': 'task', 'text': 'Send the invoice'},
    {'id': '2', 'kind': 'action', 'text': 'Click Send', 'outcome': 'running'},
    {'bad': true},
  ],
  'isAutoApproveOn': false,
});

void main() {
  group('pairing link', () {
    test('reads the desktop QR link', () {
      final invite = parsePairingLink(link())!;
      expect(invite.server, 'https://api.ghostpointer.com');
      expect(invite.code, '012Z0ZAHJY');
      expect(invite.desktopId, desktopId);
      expect(invite.desktopPublicKey, desktopKey);
      expect(invite.desktopName, "Emma's Mac");
      expect(invite.secret, 'BQUFBQUFBQUFBQUFBQUFBQ');
    });

    test('allows plain http only for a development server nearby', () {
      expect(parsePairingLink(link(server: 'http://127.0.0.1:8787')), isNotNull);
      expect(parsePairingLink(link(server: 'http://192.168.1.20:8787')), isNotNull);
      expect(parsePairingLink(link(server: 'http://evil.example.com')), isNull);
    });

    test('refuses anything that is not a whole, valid link', () {
      expect(parsePairingLink('https://ghostpointer.com'), isNull);
      expect(parsePairingLink(link(code: 'short')), isNull);
      expect(parsePairingLink(link(key: 'nope')), isNull);
      expect(parsePairingLink(link(secret: '')), isNull);
      expect(parsePairingLink(link().replaceFirst('v=1', 'v=2')), isNull);
    });
  });

  group('state from the desktop', () {
    test('reads the task, the card and the steps (skipping broken ones)', () {
      final state = parseRemoteState(stateJson(card: {'id': 'card-0001', 'mode': 'confirm', 'kind': 'connector', 'step': 3, 'action': 'Gmail: send email', 'details': 'To: maria@acme.test', 'autoApproveAt': 5000}))!;
      expect(state.status, 'waiting-for-you');
      expect(state.isRunning, isTrue);
      expect(state.card!.mode, 'confirm');
      expect(state.card!.details, 'To: maria@acme.test');
      expect(state.card!.autoApproveAt, 5000);
      expect(state.log.map((entry) => entry.text), ['Send the invoice', 'Click Send']);
    });

    test('refuses other messages', () {
      expect(parseRemoteState('{"type":"state","v":2}'), isNull);
      expect(parseRemoteState('nope'), isNull);
      expect(parseRemoteState(stateJson(status: 'hacking')), isNull);
      expect(parseRemoteState(stateJson(card: {'id': 'c', 'mode': 'pay', 'step': 1, 'action': 'x'}))!.card, isNull);
    });
  });

  group('commands', () {
    test('are wrapped with an id and time', () {
      final message = jsonDecode(commandMessage(id: 'msg-00000001', sentAt: 42, command: answerCommand('card-0001', 'allow-once', text: '  blue ')));
      expect(message, {
        'v': 1,
        'id': 'msg-00000001',
        'sentAt': 42,
        'command': {'type': 'answer', 'cardId': 'card-0001', 'answer': 'allow-once', 'text': 'blue'},
      });
      expect(helloCommand(), {'type': 'hello'});
      expect(helloCommand(proof: 'p'), {'type': 'hello', 'proof': 'p'});
      expect(stopCommand(), {'type': 'stop'});
      expect(holdCommand('card-0001'), {'type': 'hold', 'cardId': 'card-0001'});
      expect(messageCommand('  also cc Tom '), {'type': 'message', 'text': 'also cc Tom'});
    });

    test('the message box shows while the agent works or to follow up, but not over a card with its own box', () {
      final running = parseRemoteState(stateJson(status: 'acting'))!;
      final done = parseRemoteState(stateJson(status: 'done'))!;
      final followable = parseRemoteState(stateJson(status: 'done').replaceFirst('"isAutoApproveOn":false', '"isAutoApproveOn":false,"canFollowUp":true'))!;
      RemoteCard card(String mode) => RemoteCard(id: 'c', mode: mode, kind: 'computer', step: 1, action: 'a');
      expect(composerHint(running, null), 'Message the agent');
      expect(composerHint(running, card('approve')), 'Message the agent');
      expect(composerHint(running, card('question')), isNull);
      expect(composerHint(running, card('paused')), isNull);
      expect(composerHint(followable, null), 'Follow up on this task');
      expect(composerHint(done, null), isNull);
    });

    test('cards offer the same buttons as the desktop', () {
      RemoteCard card(String mode, {bool mightSubmit = false, String kind = 'computer'}) => RemoteCard(id: 'c', mode: mode, kind: kind, step: 1, action: 'a', mightSubmit: mightSubmit);
      expect(buttonsFor(card('approve')).map((button) => button.answer), ['allow-once', 'allow-for-task', 'deny']);
      expect(buttonsFor(card('approve')).map((button) => button.label), ['Allow', 'Allow mouse & keyboard for this task', "Don't"]);
      expect(buttonsFor(card('approve', mightSubmit: true)).map((button) => button.answer), ['allow-once', 'deny']);
      expect(buttonsFor(card('approve', kind: 'connector'))[1].label, 'Always allow this for this task');
      expect(buttonsFor(card('confirm')).first.label, 'Yes, do it');
      expect(buttonsFor(card('question')).map((button) => button.answer), ['deny']);
      expect(buttonsFor(card('paused')).map((button) => button.answer), ['allow-once']);
    });
  });

  group('phone model', () {
    final waiting = parseRemoteState(stateJson(card: {'id': 'card-0001', 'mode': 'approve', 'kind': 'computer', 'step': 1, 'action': 'Click Send'}))!;
    final later = parseRemoteState(stateJson(sentAt: 2000, status: 'acting'))!;

    test('shows the newest state, ignoring duplicates and late arrivals', () {
      var model = advancePhone(const PhoneModel(), const Connected());
      expect(model.connection, Connection.live);
      model = advancePhone(model, StateReceived('m2', later));
      model = advancePhone(model, StateReceived('m1', waiting));
      expect(model.state!.status, 'acting');
      final again = advancePhone(model, StateReceived('m2', waiting));
      expect(identical(again, model), isTrue);
    });

    test('hides a card once answered here, until the desktop moves on', () {
      var model = advancePhone(const PhoneModel(), StateReceived('m1', waiting));
      expect(model.card!.id, 'card-0001');
      model = advancePhone(model, const CardAnswered('card-0001'));
      expect(model.card, isNull);
      model = advancePhone(model, StateReceived('m3', parseRemoteState(stateJson(sentAt: 1500, card: {'id': 'card-0001', 'mode': 'approve', 'step': 1, 'action': 'Click Send'}))!));
      expect(model.card, isNull);
      model = advancePhone(model, StateReceived('m4', later));
      expect(model.answeredCardId, isNull);
    });

    test('forgets the desktop when unpaired', () {
      final model = advancePhone(advancePhone(const PhoneModel(), StateReceived('m1', waiting)), const Unpaired());
      expect(model.state, isNull);
      expect(model.connection, Connection.unpaired);
    });
  });

  group('event stream', () {
    test('parses events split across chunks', () {
      var step = advanceSse('', 'event: message\ndata: {"a"');
      expect(step.messages, isEmpty);
      step = advanceSse(step.buffer, ':1}\r');
      step = advanceSse(step.buffer, '\n\r\nevent: ping\ndata: {}\n\n');
      expect(step.messages.map((message) => '${message.event} ${message.data}'), ['message {"a":1}', 'ping {}']);
    });
  });
}
