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
      final message = jsonDecode(commandMessage(id: 'msg-00000001', sentAt: 42, seq: 7, command: answerCommand('card-0001', 'allow-once', text: '  blue ')));
      expect(message, {
        'v': 1,
        'id': 'msg-00000001',
        'sentAt': 42,
        'seq': 7,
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

  group('slideshow', () {
    final runState = stateJson(status: 'acting').replaceFirst('"isAutoApproveOn":false', '"isAutoApproveOn":false,"runId":"1"');

    test('reads frames and pointers, refusing broken ones', () {
      final frame = parseDesktopMessage(frameJson()) as RemoteFrame;
      expect(frame.image, [1, 2, 3]);
      expect(frame.width, 960);
      final pointer = parseDesktopMessage(pointerJson()) as RemotePointer;
      expect((pointer.x, pointer.y, pointer.label), (0.5, 0.25, 'Click Send'));
      expect(parseDesktopMessage(pointerJson(x: 1.5)), isNull);
      expect(parseDesktopMessage(frameJson().replaceFirst('"width":960', '"width":0')), isNull);
      expect(parseDesktopMessage('{"type":"frame","v":1}'), isNull);
    });

    test('puts each point on the last picture, repeating the picture for a second point', () {
      var model = feed(const PhoneModel(), 's1', runState);
      model = feed(model, 'f1', frameJson());
      model = feed(model, 'p1', pointerJson());
      model = feed(model, 'p2', pointerJson(id: 'p2', x: 0.9));
      model = feed(model, 'f2', frameJson(id: 'f2'));
      expect(model.visibleSlides.map((slide) => '${slide.frame.id}:${slide.pointer?.x}'), ['f1:0.5', 'f1:0.9', 'f2:null']);
      expect(identical(feed(model, 'f2', frameJson(id: 'f2')), model), isTrue);
    });

    test("a new task's first picture starts a new slideshow, shown once the desktop shows that task", () {
      var model = feed(const PhoneModel(), 's1', runState);
      model = feed(model, 'f1', frameJson());
      model = feed(model, 'f2', frameJson(id: 'f2', runId: '2'));
      expect(model.slides.map((slide) => slide.frame.id), ['f2']);
      expect(model.visibleSlides, isEmpty);
      model = feed(model, 's2', runState.replaceFirst('"runId":"1"', '"runId":"2"').replaceFirst('"sentAt":1000', '"sentAt":3000'));
      expect(model.visibleSlides.map((slide) => slide.frame.id), ['f2']);
      expect(feed(model, 'p9', pointerJson(id: 'p9', runId: '1')).slides.last.pointer, isNull);
    });

    test('keeps at most 60 pictures', () {
      var model = feed(const PhoneModel(), 's1', runState);
      for (var at = 0; at < 70; at += 1) {
        model = feed(model, 'f$at', frameJson(id: 'f$at'));
      }
      expect(model.slides.length, maximumSlides);
      expect(model.slides.first.frame.id, 'f10');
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

String frameJson({String id = 'f1', String runId = '1', int sentAt = 1000}) =>
    jsonEncode({'type': 'frame', 'v': 1, 'id': id, 'sentAt': sentAt, 'runId': runId, 'jpegBase64': base64Encode([1, 2, 3]), 'width': 960, 'height': 600});
String pointerJson({String id = 'p1', String runId = '1', double x = 0.5}) =>
    jsonEncode({'type': 'pointer', 'v': 1, 'id': id, 'sentAt': 1100, 'runId': runId, 'x': x, 'y': 0.25, 'label': 'Click Send'});

PhoneModel feed(PhoneModel model, String messageId, String json) => switch (parseDesktopMessage(json)) {
  final RemoteState state => advancePhone(model, StateReceived(messageId, state)),
  final RemoteFrame frame => advancePhone(model, FrameReceived(messageId, frame)),
  final RemotePointer pointer => advancePhone(model, PointerReceived(messageId, pointer)),
  _ => model,
};
