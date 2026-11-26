import 'package:flutter_test/flutter_test.dart';
import 'package:ghostpointer_mobile/core/phone_model.dart';
import 'package:ghostpointer_mobile/core/protocol.dart';
import 'package:ghostpointer_mobile/core/sealed_box.dart';
import 'package:ghostpointer_mobile/core/security.dart';
import 'package:ghostpointer_mobile/services/remote_link.dart';
import 'package:ghostpointer_mobile/services/storage.dart';

void main() {
  group('what needs Face ID / Touch ID / the passcode', () {
    test('anything that makes the agent act', () {
      expect(needsUnlock(answerCommand('c', 'allow-once')), isTrue);
      expect(needsUnlock(answerCommand('c', 'allow-for-task')), isTrue);
      expect(needsUnlock(startCommand('x', allowComputer: true)), isTrue);
      expect(needsUnlock(runProcessCommand('p', const [ProcessRow('r', {})], const {})), isTrue);
      expect(needsUnlock(continueCommand('c', 'more')), isTrue);
      expect(needsUnlock(messageCommand('also send it')), isTrue);
      expect(needsUnlock(setAutoApproveCommand(true)), isTrue);
    });

    test('never for saying no, stopping or looking: stopping the agent is always one tap', () {
      expect(needsUnlock(answerCommand('c', 'deny')), isFalse);
      expect(needsUnlock(answerCommand('c', 'stop')), isFalse);
      expect(needsUnlock(stopCommand()), isFalse);
      expect(needsUnlock(holdCommand('c')), isFalse);
      expect(needsUnlock(helloCommand()), isFalse);
      expect(needsUnlock(listScreensCommand()), isFalse);
      expect(needsUnlock(setAutoApproveCommand(false)), isFalse);
      expect(needsUnlock(setStudyModeCommand(true)), isFalse);
    });
  });

  group('when the app locks', () {
    final now = DateTime(2026, 11, 26, 12);
    test('asks again 30 seconds after unlocking', () {
      expect(isWithinGrace(now.subtract(const Duration(seconds: 10)), now), isTrue);
      expect(isWithinGrace(now.subtract(const Duration(seconds: 30)), now), isFalse);
      expect(isWithinGrace(null, now), isFalse);
      expect(isWithinGrace(now.add(const Duration(seconds: 5)), now), isFalse);
    });

    test('locks after a minute away (or if the clock went back)', () {
      expect(shouldLockOnReturn(now.subtract(const Duration(seconds: 20)), now), isFalse);
      expect(shouldLockOnReturn(now.subtract(const Duration(minutes: 1)), now), isTrue);
      expect(shouldLockOnReturn(null, now), isTrue);
      expect(shouldLockOnReturn(now.add(const Duration(minutes: 5)), now), isTrue);
    });
  });

  test('the command counter always rises, even if the saved one was lost', () {
    expect(nextCommandSeq(0, 1000), 1000);
    expect(nextCommandSeq(1000, 1000), 1001);
    expect(nextCommandSeq(5000, 1000), 5001);
  });

  test('a declined Face ID sends nothing and leaves the card showing', () async {
    final reasons = <String>[];
    final link = RemoteLink(
      session: const Session(server: 'http://127.0.0.1:1', token: 't', email: ''),
      keyPair: const KeyPairStrings(publicKey: 'zo060cy2M-x7cMF4FKXHbs0CloUFDTRHRboFhw5YfVk', privateKey: 'AgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgI'),
      desktop: const PairedDesktop(id: 'd', name: 'MacBook', publicKey: 'pOCSkrZRwni5dyxWn1-puxPZBrRqtoyd-dwrRAn4ogk', phoneId: 'p'),
      confirmOwner: (reason) async {
        reasons.add(reason);
        return false;
      },
    );
    const card = RemoteCard(id: 'card-1', mode: 'approve', kind: 'computer', step: 1, action: 'Click Pay');
    await link.answer(card, 'allow-once');
    expect(reasons, ['Approve: Click Pay']);
    expect(link.model.value.answeredCardId, isNull);
    expect(await link.startTask('Book it', allowComputer: true), isFalse);
    expect(reasons.last, 'Start a task on MacBook');
    expect(link.model.value, isA<PhoneModel>());
  });
}
