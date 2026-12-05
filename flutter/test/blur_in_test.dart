import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wasla/core/widgets/blur_in.dart';

/// Blur to clear: content lands out of focus and settles. The filter has to
/// be gone once it is sharp — a blur is a full GPU pass per frame and the
/// screen would keep paying for it long after the animation ended.
void main() {
  double? sigmaOf(WidgetTester tester) {
    final filtered = tester.widgetList<ImageFiltered>(find.byType(ImageFiltered));
    if (filtered.isEmpty) return null;
    final filter = filtered.first.imageFilter;
    // ImageFilter has no public getters; it prints as
    // "ImageFilter.blur(10.0, 10.0, decal)", so the first number is sigmaX.
    final match = RegExp(r'blur\(([\d.]+)').firstMatch(filter.toString());
    return match == null ? null : double.parse(match.group(1)!);
  }

  Future<void> pump(WidgetTester tester, {bool reduceMotion = false}) async {
    await tester.pumpWidget(MediaQuery(
      data: MediaQueryData(disableAnimations: reduceMotion),
      child: const Directionality(
        textDirection: TextDirection.rtl,
        child: BlurIn(child: Text('استروف')),
      ),
    ));
  }

  testWidgets('it arrives blurred and dim, then clears and drops the filter', (tester) async {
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
    expect(find.byType(ImageFiltered), findsNothing, reason: 'nothing keeps blurring a sharp card');
    expect(find.byType(Opacity), findsNothing);
    expect(find.text('استروف'), findsOneWidget);
  });

  testWidgets('a later row starts after an earlier one', (tester) async {
    await tester.pumpWidget(const Directionality(
      textDirection: TextDirection.rtl,
      child: BlurIn(delay: Duration(milliseconds: 140), child: Text('سوق البركة')),
    ));

    // Waiting its turn: fully out of focus and holding there, rather than
    // sitting sharp and then blurring when the stagger reaches it.
    final waiting = sigmaOf(tester);
    expect(waiting, greaterThan(5));
    await tester.pump(const Duration(milliseconds: 120));
    expect(sigmaOf(tester), waiting, reason: 'the delay has not elapsed');

    // Its turn comes and it starts resolving. The first pump past the delay
    // only starts the controller, so progress shows on the one after it.
    await tester.pump(const Duration(milliseconds: 40));
    await tester.pump(const Duration(milliseconds: 200));
    expect(sigmaOf(tester), lessThan(waiting!));

    await tester.pumpAndSettle();
    expect(find.byType(ImageFiltered), findsNothing);
    expect(find.text('سوق البركة'), findsOneWidget);
  });

  testWidgets('reduced motion gets the content, not the effect', (tester) async {
    await pump(tester, reduceMotion: true);

    expect(find.byType(ImageFiltered), findsNothing);
    expect(find.byType(Opacity), findsNothing);
    expect(find.text('استروف'), findsOneWidget);
  });

  test('the blur filter exposes its sigma, which the widget test reads', () {
    // Guards the regex above: if Flutter ever changes the description, the
    // widget tests would silently stop measuring anything.
    final f = ui.ImageFilter.blur(sigmaX: 7.5, sigmaY: 7.5);
    expect(f.toString(), contains('blur(7.5'));
  });
}
