import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ghostpointer_mobile/core/phone_model.dart';
import 'package:ghostpointer_mobile/core/protocol.dart';
import 'package:ghostpointer_mobile/core/sealed_box.dart';
import 'package:ghostpointer_mobile/screens/home.dart';
import 'package:ghostpointer_mobile/screens/new_task.dart';
import 'package:ghostpointer_mobile/screens/processes.dart';
import 'package:ghostpointer_mobile/services/remote_link.dart';
import 'package:ghostpointer_mobile/services/storage.dart';
import 'package:ghostpointer_mobile/ui/screen_picture.dart';
import 'package:ghostpointer_mobile/ui/theme.dart';

final _pixel = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8/5+hHgAHggJ/PchI7wAAAABJRU5ErkJggg==');

/// A link that never connects (start() isn't called): the test sets what it shows.
RemoteLink _link(PhoneModel model) {
  final link = RemoteLink(
    session: const Session(server: 'http://127.0.0.1:1', token: 't', email: ''),
    keyPair: const KeyPairStrings(publicKey: 'zo060cy2M-x7cMF4FKXHbs0CloUFDTRHRboFhw5YfVk', privateKey: 'AgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgI'),
    desktop: const PairedDesktop(id: 'd', name: 'MacBook', publicKey: 'pOCSkrZRwni5dyxWn1-puxPZBrRqtoyd-dwrRAn4ogk', phoneId: 'p'),
  );
  link.model.value = model;
  return link;
}

void main() {
  testWidgets('the live picture stays in view while answering a question with the keyboard up', (tester) async {
    tester.view.physicalSize = const Size(1179, 2556);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final state = RemoteState(
      id: 's',
      sentAt: 1,
      seq: 1,
      desktopName: 'MacBook',
      status: 'waiting-for-you',
      task: 'Book a table for two on Friday',
      card: const RemoteCard(id: 'card-1', mode: 'question', kind: 'connector', step: 4, action: 'Which time works: 7:00 or 8:30?', choices: ['7:00', '8:30']),
      log: [for (var at = 0; at < 30; at += 1) RemoteLogEntry(id: '$at', kind: 'action', text: 'Step $at', outcome: 'done')],
      isAutoApproveOn: false,
      runId: 'r',
    );
    final frame = RemoteFrame(id: 'f', sentAt: 1, runId: 'r', image: _pixel, width: 960, height: 600);
    final link = _link(PhoneModel(connection: Connection.live, state: state, slides: [Slide(frame: frame, pointer: const RemotePointer(id: 'p', sentAt: 1, runId: 'r', x: 0.5, y: 0.5, label: 'Click Reserve'))]));

    await tester.pumpWidget(MaterialApp(theme: lightTheme(), home: HomeScreen(link: link, onLeave: () {})));
    await tester.pumpAndSettle();

    // The keyboard comes up for the answer box, and the list scrolls to it.
    tester.view.viewInsets = const FakeViewPadding(bottom: 336 * 3);
    await tester.tap(find.byType(TextField).first);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byType(TextField).first);
    await tester.pumpAndSettle();

    final screenHeight = tester.view.physicalSize.height / tester.view.devicePixelRatio;
    final picture = tester.getRect(find.byType(ScreenPicture));
    expect(picture.top, greaterThanOrEqualTo(0));
    expect(picture.bottom, lessThan(screenHeight - 336));
    final field = tester.getRect(find.byType(TextField).first);
    expect(field.top, greaterThan(picture.bottom));
    expect(field.bottom, lessThanOrEqualTo(screenHeight - 336));
    expect(find.text('Book a table for two on Friday'), findsOneWidget);
  });

  testWidgets('the live picture stays in view while typing a follow-up', (tester) async {
    tester.view.physicalSize = const Size(1179, 2556);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final state = RemoteState(
      id: 's',
      sentAt: 1,
      seq: 1,
      desktopName: 'MacBook',
      status: 'done',
      task: 'Book a table for two on Friday',
      card: null,
      log: [for (var at = 0; at < 30; at += 1) RemoteLogEntry(id: '$at', kind: 'action', text: 'Step $at', outcome: 'done')],
      isAutoApproveOn: false,
      canFollowUp: true,
      runId: 'r',
    );
    final frame = RemoteFrame(id: 'f', sentAt: 1, runId: 'r', image: _pixel, width: 960, height: 600);
    final link = _link(PhoneModel(connection: Connection.live, state: state, slides: [Slide(frame: frame)]));
    await tester.pumpWidget(MaterialApp(theme: lightTheme(), home: HomeScreen(link: link, onLeave: () {})));
    await tester.pumpAndSettle();

    tester.view.viewInsets = const FakeViewPadding(bottom: 336 * 3);
    await tester.tap(find.widgetWithText(TextField, 'Follow up on this task'));
    await tester.pumpAndSettle();

    final screenHeight = tester.view.physicalSize.height / tester.view.devicePixelRatio;
    final picture = tester.getRect(find.byType(ScreenPicture));
    final box = tester.getRect(find.widgetWithText(TextField, 'Follow up on this task'));
    expect(picture.top, greaterThanOrEqualTo(0));
    expect(box.top, greaterThan(picture.bottom));
    expect(box.bottom, lessThanOrEqualTo(screenHeight - 336));
  });

  testWidgets('New task and a Watch me process fit a phone, with every desktop choice', (tester) async {
    tester.view.physicalSize = const Size(1179, 2556);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    const process = RemoteProcess(
      id: 'proc-0001',
      name: 'Add a customer to the CRM with a long name that wraps',
      summary: 'Adds a customer',
      steps: ['Open the CRM', 'Click New'],
      inputs: [
        ProcessInput(key: 'name', label: 'Name', description: 'Customer name', example: 'Ada', isSecret: false),
        ProcessInput(key: 'password', label: 'Password', description: 'CRM password', isSecret: true),
      ],
    );
    final state = RemoteState(
      id: 's',
      sentAt: 1,
      seq: 1,
      desktopName: 'MacBook',
      status: 'done',
      task: '',
      card: null,
      log: const [],
      isAutoApproveOn: false,
      setup: const RemoteSetup(isComputerAvailable: true, connectors: ['Gmail', 'Notion'], processes: [process]),
    );
    final link = _link(PhoneModel(connection: Connection.live, state: state, screens: const [ScreenOption(id: '1', title: 'Left screen', detail: 'Built-in'), ScreenOption(id: '2', title: 'Right screen', detail: 'LG')]));

    await tester.pumpWidget(MaterialApp(theme: lightTheme(), home: NewTaskScreen(link: link)));
    await tester.pumpAndSettle();
    expect(find.text('Let it use my mouse and keyboard'), findsOneWidget);
    expect(find.text('Submit for me without asking'), findsOneWidget);
    expect(find.text('Study mode'), findsOneWidget);
    await tester.tap(find.text('Let it use my mouse and keyboard'));
    await tester.pumpAndSettle();
    expect(find.text('Which screen should it work on?'), findsOneWidget);

    await tester.pumpWidget(MaterialApp(theme: lightTheme(), home: ProcessRunScreen(link: link, processId: 'proc-0001')));
    await tester.pumpAndSettle();
    expect(find.text('Run 1'), findsOneWidget);
    await tester.tap(find.text('Add another run'));
    await tester.pumpAndSettle();
    expect(find.text('Run 2'), findsOneWidget);
    await tester.scrollUntilVisible(find.widgetWithText(TextField, 'Password'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.widgetWithText(TextField, 'Password'), findsOneWidget);
    expect(find.text('Which screen should it work on?'), findsOneWidget);
  });
}
