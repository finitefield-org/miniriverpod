import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miniriverpod/miniriverpod.dart';
import 'package:miniriverpod_sample/main.dart';

Widget _sampleApp() => ProviderScope(
  overrides: [
    ProductProvider.fallback.overrideWithValue(
      ProductProvider(search: 'jeans'),
    ),
  ],
  child: const MyApp(),
);

void main() {
  testWidgets('Mini Riverpod PoC sample renders and disposes cleanly', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(_sampleApp());

    expect(find.text('Mini Riverpod PoC'), findsOneWidget);

    await tester.pump(const Duration(seconds: 1));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a successful rename persists in both user sections', (
    tester,
  ) async {
    await tester.pumpWidget(_sampleApp());
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pump();
    expect(find.text('Hello, Alice!'), findsOneWidget);
    expect(find.text('User: Alice'), findsOneWidget);

    final rename = find.text('Rename to John');
    await tester.ensureVisible(rename);
    await tester.pump();
    await tester.tap(rename);
    await tester.pump();
    expect(find.text('Renaming...'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    expect(find.text('Rename again'), findsOneWidget);
    expect(find.text('User: John'), findsOneWidget);
    expect(find.text('Hello, John!'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}
