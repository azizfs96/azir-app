import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wasla/core/widgets/blur_reveal.dart';

/// A photo arrives out of focus and sharpens, instead of replacing its empty
/// slot in one frame. The two things that keep it usable in a grid: it never
/// fades (so nothing shows through to what sits behind the slot), and the
/// filter is gone once the photo is sharp — a blur is a GPU pass per frame.
void main() {
  double? sigmaOf(WidgetTester tester) {
    final filtered = tester.widgetList<ImageFiltered>(find.byType(ImageFiltered));
    if (filtered.isEmpty) return null;
    // ImageFilter has no public getters; it prints as
    // "ImageFilter.blur(6.0, 6.0, decal)", so the first number is sigmaX.
    final match = RegExp(r'blur\(([\d.]+)').firstMatch(filtered.first.imageFilter.toString());
    return match == null ? null : double.parse(match.group(1)!);
  }

  Future<void> pump(WidgetTester tester, {bool reduceMotion = false, double sigma = 6}) async {
    await tester.pumpWidget(MediaQuery(
      data: MediaQueryData(disableAnimations: reduceMotion),
      child: Directionality(
        textDirection: TextDirection.rtl,
        child: Center(
          child: SizedBox(
            width: 64,
            height: 64,
            child: BlurReveal(sigma: sigma, child: const ColoredBox(color: Colors.teal)),
          ),
        ),
      ),
    ));
  }

  testWidgets('the photo starts out of focus, sharpens, and drops the filter', (tester) async {
    await pump(tester);

    final start = sigmaOf(tester);
    expect(start, isNotNull, reason: 'the first frame is out of focus');
    expect(start, closeTo(6, 0.01));

    await tester.pump(const Duration(milliseconds: 180));
    final mid = sigmaOf(tester);
    expect(mid, isNotNull);
    expect(mid, lessThan(start!), reason: 'it is resolving');
    expect(mid, greaterThan(0), reason: 'and is not there yet');

    await tester.pumpAndSettle();
    expect(find.byType(ImageFiltered), findsNothing, reason: 'nothing keeps blurring a sharp photo');
    expect(find.byType(ColoredBox), findsOneWidget);
  });

  testWidgets('it never fades, so nothing shows through the slot', (tester) async {
    await pump(tester);

    // An Opacity anywhere would let the page behind the photo show through on
    // its first frames, which is the pop this replaces, not a fix for it.
    expect(find.byType(Opacity), findsNothing);
    expect(find.byType(FadeTransition), findsNothing);
  });

  testWidgets('reduced motion gets the photo, not the effect', (tester) async {
    await pump(tester, reduceMotion: true);

    expect(find.byType(ImageFiltered), findsNothing);
    expect(find.byType(ColoredBox), findsOneWidget);
  });

  test('the blur scales with the slot, and stays within sane bounds', () {
    double at(double w, double h) => BlurReveal.sigmaFor(BoxConstraints.tightFor(width: w, height: h));

    // A thumbnail gets a gentle blur, a banner a deeper one.
    expect(at(60, 60), closeTo(5.45, 0.01));
    expect(at(390, 180), greaterThan(at(60, 60)));

    // Never a smudge, never invisible.
    expect(at(1000, 1000), 12);
    expect(at(10, 10), 3);

    // The short side decides, so a wide strip is not over-blurred.
    expect(at(390, 44), at(44, 44));

    // An unbounded slot still gets a sensible default rather than infinity.
    expect(BlurReveal.sigmaFor(const BoxConstraints()), 6);
  });

  test('the blur filter prints its sigma, which the widget tests read', () {
    // Guards the regex above: if Flutter ever changes the description, the
    // widget tests would silently stop measuring anything.
    expect(ui.ImageFilter.blur(sigmaX: 7.5, sigmaY: 7.5).toString(), contains('blur(7.5'));
  });
}
