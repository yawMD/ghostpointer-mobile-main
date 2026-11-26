/// Development: checks Listen's server calls with the app's own code (no microphone):
/// `dart run tool/listen_smoke.dart <server> <token>`.
library;

import 'dart:io';

import 'package:ghostpointer_mobile/core/listen.dart';
import 'package:ghostpointer_mobile/services/api.dart';

Future<void> main(List<String> arguments) async {
  final api = Api(server: arguments[0], token: arguments[1]);
  final url = await api.listenTranscriptionUrl();
  stdout.writeln('listen: speech-to-text at ${url.host} (${url.scheme})');
  final documents = await api.listenDocuments();
  stdout.writeln('listen: ${documents.length} documents');
  final question = 'What is the capital of France?';
  stdout.writeln('listen: question is ${isLikelyQuestion(question) ? '' : 'NOT '}detected');
  final answer = StringBuffer();
  await for (final text in api.listenAnswer(listenAnswerBody(documentIds: const [], context: 'A quick check.', transcript: [question], question: question))) {
    answer.write(text);
  }
  stdout.writeln('listen: answer: ${answer.toString().replaceAll('\n', ' ')}');
  api.close();
}
