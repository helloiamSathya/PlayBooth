import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playbooth/ui/theme.dart';
import 'package:playbooth/ui/widgets.dart';

void main() {
  Future<List<int>> pumpShelf(WidgetTester t, TargetPlatform platform, {int count = 20}) async {
    final opened = <int>[];
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark).copyWith(platform: platform),
        home: Scaffold(
          body: Shelf(
            title: 'Series',
            height: 200,
            children: [
              for (var i = 0; i < count; i++)
                SizedBox(
                  width: 140,
                  child: Tap(onTap: () => opened.add(i), child: Text('T$i')),
                ),
            ],
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    return opened;
  }

  double offset(WidgetTester t) => t.state<ScrollableState>(find.byType(Scrollable)).position.pixels;
  final left = find.byTooltip('Previous titles'), right = find.byTooltip('More titles');

  testWidgets('on Windows the arrows reach every title and hide at the ends', (t) async {
    final opened = await pumpShelf(t, TargetPlatform.windows);
    expect(left, findsNothing);
    for (var i = 0; i < 20 && right.evaluate().isNotEmpty; i++) {
      await t.tap(right);
      await t.pumpAndSettle();
    }
    expect(find.text('T19').hitTestable(), findsOneWidget);
    expect(right, findsNothing);
    for (var i = 0; i < 20 && left.evaluate().isNotEmpty; i++) {
      await t.tap(left);
      await t.pumpAndSettle();
    }
    expect(offset(t), 0);
    expect(opened, isEmpty);
  });

  for (final kind in [PointerDeviceKind.mouse, PointerDeviceKind.touch]) {
    testWidgets('on Windows a ${kind.name} drag moves the row and a click opens a title', (t) async {
      final opened = await pumpShelf(t, TargetPlatform.windows);
      await t.drag(find.text('T3'), const Offset(-300, 0), kind: kind);
      await t.pumpAndSettle();
      expect(offset(t), greaterThan(200));
      expect(opened, isEmpty);
      await t.tap(find.text('T4'), kind: kind);
      expect(opened, [4]);
    });
  }

  testWidgets('no arrows when everything fits, or on the phone', (t) async {
    await pumpShelf(t, TargetPlatform.windows, count: 3);
    expect(right, findsNothing);
    await pumpShelf(t, TargetPlatform.android);
    expect(right, findsNothing);
  });
}
