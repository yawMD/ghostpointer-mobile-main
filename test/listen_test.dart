import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:ghostpointer_mobile/core/listen.dart';

void main() {
  test('updates a turn in place until it ends, never back to partial', () {
    var step = applyTurn(const [], turnOrder: 0, text: 'what is your', isFinal: false, at: 1);
    expect(step.finished, isNull);
    step = applyTurn(step.lines, turnOrder: 0, text: 'What is your notice period?', isFinal: true, at: 2);
    expect(step.lines.single.text, 'What is your notice period?');
    expect(step.finished?.text, 'What is your notice period?');
    final again = applyTurn(step.lines, turnOrder: 0, text: 'what is', isFinal: false, at: 3);
    expect(again.lines.single.text, 'What is your notice period?');
    expect(applyTurn(step.lines, turnOrder: 1, text: '  ', isFinal: false, at: 4).lines, hasLength(1));
  });

  test('spots questions like the desktop', () {
    expect(isLikelyQuestion('What is your notice period?'), isTrue);
    expect(isLikelyQuestion('So tell me about a time you failed'), isTrue);
    expect(isLikelyQuestion('Great. Walk me through your last project'), isTrue);
    expect(isLikelyQuestion('Thanks, that makes sense.'), isFalse);
    expect(isLikelyQuestion('Why?'), isFalse);
  });

  test('sends recent lines under a budget, all as the other side', () {
    final lines = [for (var at = 0; at < 5; at += 1) ListenLine(turnOrder: at, text: 'line $at ${'x' * 10}', isFinal: true, startedAt: at)];
    final recent = recentLines(lines, 40);
    expect(recent.last, startsWith('line 4'));
    expect(recent.length, lessThan(5));
    final body = listenAnswerBody(documentIds: const ['d'], context: 'notes', transcript: recent, question: 'Q?');
    expect((body['transcript'] as List).every((line) => (line as Map)['speaker'] == 'them'), isTrue);
    expect(body['question'], 'Q?');
  });

  test('a newer question stops the answer still being written; 12 kept', () {
    var answers = startAnswer(const [], const ListenAnswer(id: 'a', question: 'q1', text: 'half', status: 'streaming', isAutomatic: true));
    answers = startAnswer(answers, const ListenAnswer(id: 'b', question: 'q2', text: '', status: 'streaming', isAutomatic: true));
    expect(answers.map((answer) => '${answer.id}:${answer.status}'), ['b:streaming', 'a:stopped']);
    answers = updateAnswer(answers, 'b', (answer) => answer.copyWith(text: 'done', status: 'done'));
    expect(answers.first.text, 'done');
    for (var at = 0; at < 20; at += 1) {
      answers = startAnswer(answers, ListenAnswer(id: '$at', question: 'q', text: '', status: 'streaming', isAutomatic: false));
    }
    expect(answers, hasLength(answersKept));
  });

  test('reads AssemblyAI turns and ignores everything else', () {
    expect(parseTurn('{"type":"Turn","turn_order":3,"transcript":"Hi there","end_of_turn":true}'), (turnOrder: 3, text: 'Hi there', isFinal: true));
    expect(parseTurn('{"type":"Begin"}'), isNull);
    expect(parseTurn('nope'), isNull);
  });

  test('cuts microphone audio into whole frames, carrying the rest', () {
    var step = splitFrames(Uint8List(0), Uint8List(7000), 3200);
    expect(step.frames.map((frame) => frame.length), [3200, 3200]);
    expect(step.rest.length, 600);
    step = splitFrames(step.rest, Uint8List(2600), 3200);
    expect(step.frames, hasLength(1));
    expect(step.rest, isEmpty);
  });
}
