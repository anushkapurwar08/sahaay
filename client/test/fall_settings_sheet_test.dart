import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sahaay/screens/fall_settings_sheet.dart';
import 'package:sahaay/services/fall_watch_service.dart';

void main() {
  Object? answer;

  Future<void> open(WidgetTester tester, Widget child) async {
    answer = null;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async => answer = await showDialog<Object>(
              context: context, builder: (_) => Material(child: child)),
          child: const Text('open'),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('picking all the time returns always', (tester) async {
    await open(
        tester,
        const FallSettingsSheet(
            current: FallMode.whileOpen, canRunWhenClosed: true));
    await tester.tap(find.text('All the time'));
    await tester.pumpAndSettle();
    expect(answer, FallMode.always);
  });

  testWidgets('all the time is hidden where it cannot work', (tester) async {
    await open(
        tester,
        const FallSettingsSheet(
            current: FallMode.whileOpen, canRunWhenClosed: false));
    expect(find.text('All the time'), findsNothing);
    expect(find.text('Off'), findsOneWidget);
  });

  testWidgets('nothing is turned on without a yes', (tester) async {
    await open(tester, const FallPermissionDialog());
    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();
    expect(answer, isFalse);

    await open(tester, const FallPermissionDialog());
    await tester.tap(find.text('Turn on'));
    await tester.pumpAndSettle();
    expect(answer, isTrue);
  });
}
