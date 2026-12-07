import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wasla/core/localization/strings.dart';
import 'package:wasla/core/location/device_location.dart';
import 'package:wasla/core/location/location_onboarding.dart';
import 'package:wasla/features/home/data/my_stores_repository.dart';
import 'package:wasla/features/home/presentation/home_screen.dart';
import 'package:wasla/features/menu/order_repository.dart';

/// ============================================================================
/// THE HOME CONTENT RISES AS ONE BLOCK
///
/// The owner's rule after two rejected entrances: nothing below the greeting
/// may arrive on its own schedule. The reorder card, the label and every row
/// ride one animation, the greeting stays put, and a later refresh does not
/// replay it.
/// ============================================================================
void main() {
  const storeName = 'سوق الملقا';
  const greeting = 'صباح الخير';

  Widget app(ProviderContainer container) => UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          locale: const Locale('ar'),
          supportedLocales: Strings.supported,
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: const HomeScreen(),
        ),
      );

  ProviderContainer container({
    Future<List<MyStore>>? stores,
    Future<OrderResult?>? reorder,
    bool reduceMotion = false,
  }) {
    LaunchLocationGate.ranThisSession = true; // no location prompt in a test
    final c = ProviderContainer(overrides: [
      myStoresProvider.overrideWith((ref) => stores ?? Future.value([const MyStore(token: 'MKT', name: storeName)])),
      lastReorderableOrderProvider.overrideWith((ref) => reorder ?? Future.value(null)),
      deviceLocationProvider.overrideWith((ref) => Stream.value(null)),
    ]);
    addTearDown(c.dispose);
    return c;
  }

  Future<void> pumpHome(WidgetTester tester, ProviderContainer c, {bool reduceMotion = false}) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    tester.platformDispatcher.accessibilityFeaturesTestValue = reduceMotion
        ? const FakeAccessibilityFeatures(disableAnimations: true)
        : const FakeAccessibilityFeatures();
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpWidget(app(c));
  }

  testWidgets('the content starts low and faint, rises into place, and the greeting never moves', (tester) async {
    await pumpHome(tester, container());
    await tester.pump(); // the data lands
    await tester.pump(); // the post-frame start

    final greetingY = tester.getTopLeft(find.text(greeting)).dy;
    final start = tester.getTopLeft(find.text(storeName)).dy;
    final startOpacity = tester.widget<Opacity>(
      find.ancestor(of: find.text(storeName), matching: find.byType(Opacity)).first,
    ).opacity;
    expect(startOpacity, lessThan(0.2), reason: 'it begins all but invisible');

    await tester.pump(const Duration(milliseconds: 120));
    final mid = tester.getTopLeft(find.text(storeName)).dy;
    expect(mid, lessThan(start), reason: 'it is on its way up');

    await tester.pumpAndSettle();
    final rest = tester.getTopLeft(find.text(storeName)).dy;
    expect(rest, lessThan(mid));
    expect(start - rest, closeTo(24, 1), reason: 'the whole travel is 24 pt');
    expect(tester.getTopLeft(find.text(greeting)).dy, greetingY, reason: 'the greeting is not part of the entrance');

    // Landed: the wrappers step out of the way.
    expect(find.ancestor(of: find.text(storeName), matching: find.byType(Opacity)), findsNothing);
  });

  testWidgets('the label and the rows move in lockstep', (tester) async {
    await pumpHome(tester, container());
    await tester.pump();
    await tester.pump();

    final labelStart = tester.getTopLeft(find.text('متاجري')).dy;
    final rowStart = tester.getTopLeft(find.text(storeName)).dy;
    await tester.pump(const Duration(milliseconds: 150));
    final labelMoved = labelStart - tester.getTopLeft(find.text('متاجري')).dy;
    final rowMoved = rowStart - tester.getTopLeft(find.text(storeName)).dy;

    expect(labelMoved, greaterThan(5));
    expect(rowMoved, closeTo(labelMoved, 0.5), reason: 'one animation, one offset — no stagger');
  });

  testWidgets('a refresh does not replay the entrance', (tester) async {
    final c = container();
    await pumpHome(tester, c);
    await tester.pumpAndSettle();
    final rest = tester.getTopLeft(find.text(storeName)).dy;

    c.invalidate(myStoresProvider);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(tester.getTopLeft(find.text(storeName)).dy, rest, reason: 'the list stays where it is');
    expect(find.ancestor(of: find.text(storeName), matching: find.byType(Opacity)), findsNothing);
  });

  testWidgets('the entrance waits for the reorder card so they rise together', (tester) async {
    final reorder = Completer<OrderResult?>();
    await pumpHome(tester, container(reorder: reorder.future));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    // Stores are here, the reorder query is not: nothing has moved yet.
    final held = tester.getTopLeft(find.text(storeName)).dy;
    final heldOpacity = find.ancestor(of: find.text(storeName), matching: find.byType(Opacity));
    expect(tester.widget<Opacity>(heldOpacity.first).opacity, 0, reason: 'held at the start, not landed');
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.getTopLeft(find.text(storeName)).dy, held, reason: 'held until both have settled');

    reorder.complete(null);
    await tester.pump(); // the query lands, the screen rebuilds, the start is scheduled
    await tester.pump(); // the controller starts
    await tester.pump(); // the ticker's first tick (elapsed zero)
    await tester.pump(const Duration(milliseconds: 150));
    expect(tester.getTopLeft(find.text(storeName)).dy, lessThan(held), reason: 'now it rises');
    await tester.pumpAndSettle();
  });

  testWidgets('reduce-motion gets the content in place, with no entrance', (tester) async {
    await pumpHome(tester, container(), reduceMotion: true);
    await tester.pump();
    await tester.pump();

    expect(find.text(storeName), findsOneWidget);
    expect(find.ancestor(of: find.text(storeName), matching: find.byType(Opacity)), findsNothing);
    final at = tester.getTopLeft(find.text(storeName)).dy;
    await tester.pump(const Duration(milliseconds: 150));
    expect(tester.getTopLeft(find.text(storeName)).dy, at, reason: 'in place from the first frame, nothing moves');
    await tester.pumpAndSettle();
  });
}
