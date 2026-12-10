import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miniriverpod/miniriverpod.dart';
import 'package:miniriverpod_sample/main.dart';

void main() {
  testWidgets('Mini Riverpod PoC sample renders and disposes cleanly', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ProductProvider.fallback.overrideWithValue(
            ProductProvider(search: 'jeans'),
          ),
        ],
        child: const MyApp(),
      ),
    );

    expect(find.text('Mini Riverpod PoC'), findsOneWidget);

    await tester.pump(const Duration(seconds: 1));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}
