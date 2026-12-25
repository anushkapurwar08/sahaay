import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sahaay/screens/fall_countdown_dialog.dart';

void main() {
  bool? answer;

  Future<void> open(WidgetTester tester) async {
    answer = null;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async {
            answer = await showDialog<bool>(
              context: context,
              barrierDismissible: false,
              builder: (_) => const FallCountdownDialog(seconds: 3),
            );
          },
          child: const Text('fall'),
        ),
      ),
    ));
    await tester.tap(find.text('fall'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  testWidgets('no answer sends the SOS', (tester) async {
    await open(tester);
    await tester.pump(const Duration(seconds: 1));
    expect(answer, isNull);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(answer, isTrue);
  });

  testWidgets("I'm okay cancels it", (tester) async {
    await open(tester);
    await tester.tap(find.text("I'm okay"));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 5));
    expect(answer, isFalse);
  });

  testWidgets('Send SOS now does not wait', (tester) async {
    await open(tester);
    await tester.tap(find.text('Send SOS now'));
    await tester.pumpAndSettle();
    expect(answer, isTrue);
  });
}
