import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ghostpointer_mobile/core/history.dart';
import 'package:ghostpointer_mobile/core/phone_model.dart';
import 'package:ghostpointer_mobile/core/protocol.dart';

Map<String, Object?> setupJson({List<String> connectors = const ['Gmail'], bool isComputerAvailable = true}) => {
  'isComputerAvailable': isComputerAvailable,
  'isStudyModeOn': true,
  'connectors': connectors,
  'canAskColleague': false,
  'processes': [
    {
      'id': 'proc-0001',
      'name': 'Add a customer',
      'summary': 'Adds a customer to the CRM',
      'steps': ['Open the CRM', 'Click New'],
      'inputs': [
        {'key': 'name', 'label': 'Name', 'description': 'Customer name', 'example': 'Ada', 'isSecret': false},
        {'key': 'email', 'label': 'Email', 'description': '', 'isSecret': false},
        {'key': 'password', 'label': 'Password', 'description': 'CRM password', 'isSecret': true},
      ],
    },
  ],
  'batch': {
    'processId': 'proc-0001',
    'statuses': {'row-1': 'done', 'row-2': 'running'},
  },
};

RemoteState stateWith({String status = 'done', Map<String, Object?>? setup}) => parseRemoteState(jsonEncode({
  'type': 'state',
  'v': 1,
  'id': 's1',
  'sentAt': 1,
  'seq': 1,
  'runId': 'r',
  'desktopName': 'MacBook',
  'status': status,
  'task': '',
  'card': null,
  'log': [],
  'isAutoApproveOn': false,
  'setup': setup ?? setupJson(),
}))!;

void main() {
  group('what the desktop offers', () {
    test('reads settings, connectors, processes and the running batch', () {
      final setup = stateWith().setup;
      expect(setup.isComputerAvailable, isTrue);
      expect(setup.isStudyModeOn, isTrue);
      expect(setup.connectors, ['Gmail']);
      final process = setup.processes.single;
      expect(process.ordinaryInputs.map((input) => input.key), ['name', 'email']);
      expect(process.secretInputs.single.label, 'Password');
      expect(setup.batchProcessId, 'proc-0001');
      expect(setup.batchStatuses, {'row-1': 'done', 'row-2': 'running'});
    });

    test('reads the screens to choose from and notices', () {
      final screens = parseDesktopMessage(jsonEncode({
        'type': 'screens',
        'v': 1,
        'id': 'm',
        'sentAt': 1,
        'screens': [
          {'id': '1', 'title': 'Left screen', 'detail': 'Built-in', 'thumbnailDataUrl': 'data:image/png;base64,${base64Encode([9, 9])}'},
          {'id': '2', 'title': 'Right screen', 'detail': 'LG', 'thumbnailDataUrl': ''},
        ],
      })) as RemoteScreens;
      expect(screens.screens.map((screen) => screen.title), ['Left screen', 'Right screen']);
      expect(screens.screens.first.thumbnail, [9, 9]);
      expect(screens.screens.last.thumbnail, isNull);

      final notice = parseDesktopMessage(jsonEncode({'type': 'notice', 'v': 1, 'id': 'n1', 'sentAt': 1, 'text': 'Already running'})) as RemoteNotice;
      var model = advancePhone(const PhoneModel(), NoticeReceived('n1', notice));
      expect(model.notice?.text, 'Already running');
      model = advancePhone(model, const NoticeShown());
      expect(model.notice, isNull);
      expect(advancePhone(model, NoticeReceived('n1', notice)).notice, isNull);
    });
  });

  group('new task', () {
    test('has the Agents window rules', () {
      expect(newTaskProblem(stateWith(), 'Book a table', allowComputer: false), isNull);
      expect(newTaskProblem(stateWith(status: 'acting'), 'Book a table', allowComputer: false), contains('working'));
      expect(newTaskProblem(stateWith(), '  ', allowComputer: false), contains('Type'));
      final bare = stateWith(setup: setupJson(connectors: []));
      expect(newTaskProblem(bare, 'x', allowComputer: false), contains('Add a connector'));
      expect(newTaskProblem(bare, 'x', allowComputer: true), isNull);
    });

    test('commands carry the choices', () {
      expect(startCommand(' Book it ', allowComputer: true, displayId: '2'), {'type': 'start', 'task': 'Book it', 'allowComputer': true, 'displayId': '2'});
      expect(startCommand('x', allowComputer: false), {'type': 'start', 'task': 'x', 'allowComputer': false});
      expect(setAutoApproveCommand(true), {'type': 'set-auto-approve', 'isOn': true});
      expect(setStudyModeCommand(false), {'type': 'set-study-mode', 'isOn': false});
      expect(continueCommand('c-1', ' more '), {'type': 'continue', 'conversationId': 'c-1', 'text': 'more'});
    });
  });

  group('Watch me runs', () {
    final process = stateWith().setup.processes.single;

    test('needs every detail for each filled run, and the secrets', () {
      const done = ProcessRow('row-1', {'name': 'Ada', 'email': 'ada@example.com'});
      expect(processRunProblem(process, [done], {'password': 'x'}), isNull);
      expect(processRunProblem(process, [done], {'password': ''}), contains('Password'));
      expect(processRunProblem(process, [const ProcessRow('row-1', {'name': 'Ada', 'email': ' '})], {'password': 'x'}), 'Run 1 needs Email.');
      expect(processRunProblem(process, [const ProcessRow('row-1', {})], {'password': 'x'}), contains('at least one'));
    });

    test('runs only the filled rows, trimmed', () {
      const rows = [ProcessRow('row-1', {'name': ' Ada ', 'email': 'a@x'}), ProcessRow('row-2', {'name': '', 'email': ''})];
      final toRun = rowsToRun(process, rows);
      expect(toRun.map((row) => row.id), ['row-1']);
      expect(runProcessCommand(process.id, toRun, {'password': 'p'}, displayId: '1'), {
        'type': 'run-process',
        'processId': 'proc-0001',
        'rows': [
          {
            'id': 'row-1',
            'values': {'name': 'Ada', 'email': 'a@x'},
          },
        ],
        'secrets': {'password': 'p'},
        'displayId': '1',
      });
    });

    test('a process that needs nothing runs once', () {
      const plain = RemoteProcess(id: 'p', name: 'Tidy', summary: '', steps: [], inputs: []);
      expect(processRunProblem(plain, const [ProcessRow('row-1', {})], const {}), isNull);
      expect(rowsToRun(plain, const [ProcessRow('row-1', {})]).map((row) => row.id), ['row-1']);
    });
  });

  group('history', () {
    test('reads an agent task from Chats: the ask, the steps, the screens after them and the reply', () {
      final chat = parseHistoryChat({
        'id': 'c-1',
        'title': 'Book a table',
        'messages': [
          {'id': 'm1', 'role': 'user', 'text': 'Book a table for two', 'attachments': []},
          {
            'id': 'm2',
            'role': 'assistant',
            'text': 'Booked for 7:00.',
            'agentRun': {
              'status': 'done',
              'steps': [
                {'kind': 'action', 'text': 'Open OpenTable', 'outcome': 'done'},
                {'kind': 'action', 'text': 'Click Reserve', 'outcome': 'done'},
              ],
            },
            'attachments': [
              {'id': 'a1', 'kind': 'agent-step', 'width': 1280, 'height': 800, 'stepIndex': 1},
              {'id': 'a2', 'kind': 'screenshot', 'width': 10, 'height': 10},
            ],
          },
        ],
      })!;
      expect(chat.title, 'Book a table');
      expect(chat.entries.first.isUser, isTrue);
      final run = chat.entries.last;
      expect(run.isRun, isTrue);
      expect(runStatusLabel(run.status), 'Done');
      expect(run.steps.map((step) => step.text), ['Open OpenTable', 'Click Reserve']);
      expect(run.screenshotsAfter(1).single.attachmentId, 'a1');
      expect(run.screenshotsAfter(0), isEmpty);
      expect(chat.allScreenshots.map((shot) => shot.attachmentId), ['a1']);
      expect(parseHistoryChat({'id': 1}), isNull);
    });
  });
}
