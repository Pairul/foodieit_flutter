// Keep the Material import compatible with Flutter 3.22+; material_ui is not a dependency.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:foodieit/theme/app_theme.dart';
import 'package:foodieit/widgets/common.dart';

/// [InfoRow] used a `Spacer()` between the label and an unconstrained value
/// Text, which overflowed by ~100 px on every phone once the value was a real
/// address. It now uses an [Expanded] value that wraps and ellipses.
void main() {
  Future<void> pumpAt(WidgetTester tester, double widthDp,
      {int maxLines = 2}) async {
    await tester.pumpWidget(MaterialApp(
      theme: FoodieitTheme.light,
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: widthDp,
            child: InfoRow(
              icon: Icons.location_on_outlined,
              label: 'To',
              value: 'TAR UMT, Jalan Genting Klang, Setapak, 53300 Kuala Lumpur',
              maxLines: maxLines,
            ),
          ),
        ),
      ),
    ));
    await tester.pump();
  }

  testWidgets('a long value does not overflow a narrow phone row',
      (tester) async {
    // 296 dp is the narrowest card interior on a 360 dp phone.
    await pumpAt(tester, 296);

    expect(tester.takeException(), isNull);
  });

  testWidgets('a long value does not overflow at the tightest width',
      (tester) async {
    await pumpAt(tester, 220);

    expect(tester.takeException(), isNull);
  });

  testWidgets('the label stays visible and the value still renders',
      (tester) async {
    await pumpAt(tester, 296);

    expect(find.text('To'), findsOneWidget);
    expect(
      find.textContaining('Jalan Genting Klang'),
      findsOneWidget,
      reason: 'the value must still be in the tree, just ellipsed',
    );
  });

  testWidgets('the value is ellipsed past maxLines', (tester) async {
    await pumpAt(tester, 240, maxLines: 1);

    final value = tester.widget<Text>(
      find.textContaining('Jalan Genting Klang'),
    );
    expect(value.maxLines, 1);
    expect(value.overflow, TextOverflow.ellipsis);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a short value still renders on one line', (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: FoodieitTheme.light,
      home: const Scaffold(
        body: SizedBox(
          width: 296,
          child: InfoRow(icon: Icons.storefront, label: 'From', value: 'Selera Kampung'),
        ),
      ),
    ));
    await tester.pump();

    expect(find.text('Selera Kampung'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
