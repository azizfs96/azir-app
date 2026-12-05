import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wasla/core/widgets/blur_in.dart';

/// Blur to clear: the whole page arrives out of focus and resolves at once.
///
/// One filter over the page, never one per element — per-element blurs were
/// tried and rejected because each element resolved on its own schedule. The
/// tests below pin the two things that make it usable: the page waits for its
/// content, and the filter is gone once the page is sharp (a blur is a full
/// GPU pass per frame).
void main() {
  double? sigmaOf(WidgetTester tester) {
    final filtered = tester.widgetList<ImageFiltered>(find.byType(ImageFiltered));
    if (filtered.isEmpty) return null;
    // ImageFilter has no public getters; it prints as
    // "ImageFilter.blur(10.0, 10.0, clamp)", so the first number is sigmaX.
    final match = RegExp(r'blur\(([\d.]+)').firstMatch(filtered.first.imageFilter.toString());
    return match == null ? null : double.parse(match.group(1)!);
  }

  Future<void> pump(
    WidgetTester tester, {
    bool ready = true,
    bool reduceMotion = false,
    Duration maxHold = const Duration(milliseconds: 900),
  }) async {
    await tester.pumpWidget(MediaQuery(
      data: MediaQueryData(disableAnimations: reduceMotion),
      child: Directionality(
        textDirection: TextDirection.rtl,
        child: BlurIn(ready: ready, maxHold: maxHold, child: const Text('متاجري')),
      ),
    ));
  }

  testWidgets('a ready page arrives blurred and dim, clears, and drops the filter', (tester) async {
    await pump(tester);

    final start = sigmaOf(tester);
    expect(start, isNotNull, reason: 'the first frame is out of focus');
    expect(start, greaterThan(5));
    expect(tester.widget<Opacity>(find.byType(Opacity)).opacity, lessThan(0.5));

    await tester.pump(const Duration(milliseconds: 260));
    final mid = sigmaOf(tester);
    expect(mid, isNotNull);
    expect(mid, lessThan(start!), reason: 'it is coming into focus');
    expect(mid, greaterThan(0), reason: 'and is not there yet');

    await tester.pumpAndSettle();
    expect(find.byType(ImageFiltered), findsNothing, reason: 'nothing keeps blurring a sharp page');
    expect(find.byType(Opacity), findsNothing);
    expect(find.text('متاجري'), findsOneWidget);
  });

  testWidgets('the page is held out of focus until its content has landed', (tester) async {
    await pump(tester, ready: false);

    final held = sigmaOf(tester);
    expect(held, greaterThan(5));
    await tester.pump(const Duration(milliseconds: 300));
    expect(sigmaOf(tester), held, reason: 'nothing to show yet, so it holds rather than clearing early');

    // The store list lands.
    await pump(tester, ready: true);
    await tester.pump(const Duration(milliseconds: 200));
    expect(sigmaOf(tester), lessThan(held!), reason: 'it starts resolving when the data is there');

    await tester.pumpAndSettle();
    expect(find.byType(ImageFiltered), findsNothing);
  });

  testWidgets('a slow network does not leave the customer staring at a blur', (tester) async {
    await pump(tester, ready: false, maxHold: const Duration(milliseconds: 400));

    await tester.pump(const Duration(milliseconds: 450));
    await tester.pump(const Duration(milliseconds: 200));
    expect(sigmaOf(tester), lessThan(10), reason: 'past maxHold it clears on its own');

    await tester.pumpAndSettle();
    expect(find.byType(ImageFiltered), findsNothing, reason: 'sharp even though it never got data');
  });

  testWidgets('the content arriving later does not replay the effect', (tester) async {
    await pump(tester, ready: false, maxHold: const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();
    expect(find.byType(ImageFiltered), findsNothing);

    await pump(tester, ready: true);
    await tester.pump();
    expect(find.byType(ImageFiltered), findsNothing, reason: 'a sharp page stays sharp');
  });

  testWidgets('reduced motion gets the content, not the effect', (tester) async {
    await pump(tester, reduceMotion: true);

    expect(find.byType(ImageFiltered), findsNothing);
    expect(find.byType(Opacity), findsNothing);
    expect(find.text('متاجري'), findsOneWidget);
  });

  test('the blur filter prints its sigma, which the widget tests read', () {
    // Guards the regex above: if Flutter ever changes the description, the
    // widget tests would silently stop measuring anything.
    expect(ui.ImageFilter.blur(sigmaX: 7.5, sigmaY: 7.5).toString(), contains('blur(7.5'));
  });
}
