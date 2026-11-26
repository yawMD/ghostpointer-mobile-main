import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ghostpointer_mobile/core/phone_model.dart';
import 'package:ghostpointer_mobile/core/protocol.dart';
import 'package:ghostpointer_mobile/ui/screen_picture.dart';

/// A 1×1 white PNG.
final _pixel = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8/5+hHgAHggJ/PchI7wAAAABJRU5ErkJggg==');

Slide _slide({RemotePointer? pointer}) => Slide(frame: RemoteFrame(id: 'f', sentAt: 0, runId: '1', image: _pixel, width: 960, height: 600), pointer: pointer);

Future<void> _show(WidgetTester tester, Widget picture) => tester.pumpWidget(MaterialApp(home: Scaffold(body: Center(child: SizedBox(width: 400, child: picture)))));

void main() {
  testWidgets('the cursor flies from the last point and lands on the point it acts on', (tester) async {
    await _show(tester, ScreenPicture(slide: _slide(pointer: const RemotePointer(id: 'p', sentAt: 0, runId: '1', x: 0.42, y: 0.3, label: 'Click Send')), from: const Offset(0.9, 0.9)));
    Offset tipOf() => tester.getTopLeft(find.byType(GhostCursor)) - tester.getTopLeft(find.byType(ScreenPicture)) + const Offset(22, 22);
    expect(tipOf().dx, closeTo(0.9 * 400, 0.5));
    await tester.pumpAndSettle();
    expect(tipOf().dx, closeTo(0.42 * 400, 0.5));
    expect(tipOf().dy, closeTo(0.3 * 250, 0.5));
  });

  testWidgets('a picture with no point shows no cursor unless one came before', (tester) async {
    await _show(tester, ScreenPicture(slide: _slide()));
    expect(find.byType(GhostCursor), findsNothing);
    await _show(tester, ScreenPicture(slide: _slide(), from: const Offset(0.5, 0.5)));
    expect(find.byType(GhostCursor), findsOneWidget);
  });

  test('the cursor starts from the nearest earlier point', () {
    const pointer = RemotePointer(id: 'p', sentAt: 0, runId: '1', x: 0.1, y: 0.2, label: '');
    final slides = [_slide(pointer: pointer), _slide(), _slide()];
    expect(pointBefore(slides, 2), const Offset(0.1, 0.2));
    expect(pointBefore(slides, 0), isNull);
  });
}
