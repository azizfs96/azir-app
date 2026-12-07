import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wasla/core/localization/strings.dart';
import 'package:wasla/features/auth/data/auth_repository.dart';
import 'package:wasla/core/location/device_location.dart';
import 'package:wasla/core/location/location_onboarding.dart';
import 'package:wasla/features/home/data/my_stores_repository.dart';
import 'package:wasla/features/home/presentation/home_screen.dart';
import 'package:wasla/features/menu/order_repository.dart';

/// ============================================================================
/// THE HOME CONTENT RISES AS ONE BLOCK
///
/// The entrance belongs to the store rows alone, as a staggered list: each
/// row follows the one above by 60 ms, all from ONE controller. The greeting,
/// the reorder card and the label stay put, and a later refresh does not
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
    bool signedIn = true,
  }) {
    LaunchLocationGate.ranThisSession = true; // no location prompt in a test
    final c = ProviderContainer(overrides: [
      isSignedInProvider.overrideWith((ref) async => signedIn),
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

  testWidgets('the reorder card and the label stay put; only the rows rise', (tester) async {
    const order = OrderResult(id: 7, reference: 'WSL-7', status: 'completed', total: 41, storeName: 'استروف');
    final c = container(reorder: Future.value(order));
    await c.read(lastReorderableOrderProvider.future); // the words are known before the first frame
    await pumpHome(tester, c);
    await tester.pump();
    await tester.pump();

    final cardStart = tester.getTopLeft(find.text('استروف')).dy;
    final labelStart = tester.getTopLeft(find.text('متاجري')).dy;
    final rowStart = tester.getTopLeft(find.text(storeName)).dy;
    expect(find.ancestor(of: find.text('استروف'), matching: find.byType(Opacity)), findsNothing,
        reason: 'the card is drawn solid from the first frame');

    await tester.pump(const Duration(milliseconds: 150));
    expect(tester.getTopLeft(find.text('استروف')).dy, cardStart, reason: 'the reorder card is static');
    expect(tester.getTopLeft(find.text('متاجري')).dy, labelStart, reason: 'so is the label');
    expect(rowStart - tester.getTopLeft(find.text(storeName)).dy, greaterThan(5), reason: 'the rows are the entrance');
    await tester.pumpAndSettle();
  });

  testWidgets('the rows arrive one after another, from one motion', (tester) async {
    final c = container(stores: Future.value([
      const MyStore(token: 'A', name: 'الأول'),
      const MyStore(token: 'B', name: 'الثاني'),
      const MyStore(token: 'C', name: 'الثالث'),
    ]));
    await pumpHome(tester, c);
    await tester.pump();
    await tester.pump();

    final s0 = tester.getTopLeft(find.text('الأول')).dy;
    final s2 = tester.getTopLeft(find.text('الثالث')).dy;
    await tester.pump(const Duration(milliseconds: 150));
    final moved0 = s0 - tester.getTopLeft(find.text('الأول')).dy;
    final moved2 = s2 - tester.getTopLeft(find.text('الثالث')).dy;

    expect(moved0, greaterThan(10), reason: 'the first row is well on its way');
    expect(moved2, lessThan(moved0 - 3), reason: 'the third row started later and is behind it');

    await tester.pumpAndSettle();
    expect(find.ancestor(of: find.text('الثالث'), matching: find.byType(Opacity)), findsNothing,
        reason: 'every row lands, however deep');
  });

  testWidgets('the reorder card is fixed from the first frame; its words fade in, the items line settles down', (tester) async {
    final reorder = Completer<OrderResult?>();
    await pumpHome(tester, container(reorder: reorder.future));
    await tester.pump();
    await tester.pump();

    // The frame, at its full size, before the query has answered.
    expect(find.text('كرّر آخر طلب'), findsOneWidget, reason: 'the card is on screen with its label');
    expect(find.byIcon(Icons.refresh_rounded), findsOneWidget);
    final labelBefore = tester.getTopLeft(find.text('كرّر آخر طلب')).dy;
    final listBefore = tester.getTopLeft(find.text('متاجري')).dy;

    // The words land.
    reorder.complete(const OrderResult(
      id: 7,
      reference: 'WSL-7',
      status: 'completed',
      total: 41,
      storeName: 'استروف',
      items: [OrderLineResult(name: 'كابتشينو', quantity: 1, lineTotal: 18)],
    ));
    await tester.pump();
    await tester.pump();
    final nameAt = tester.getTopLeft(find.text('استروف')).dy;
    final itemsStart = tester.getTopLeft(find.text('كابتشينو')).dy;
    Opacity opacityOf(String s) => tester.widget<Opacity>(
          find.ancestor(of: find.text(s), matching: find.byType(Opacity)).first,
        );
    expect(opacityOf('استروف').opacity, lessThan(0.2), reason: 'the words begin all but invisible');

    await tester.pump(const Duration(milliseconds: 80));
    final mid = opacityOf('استروف').opacity;
    expect(mid, greaterThan(0.2));
    expect(mid, lessThan(0.8));
    expect(tester.getTopLeft(find.text('استروف')).dy, nameAt, reason: 'the name fades where it stands: no slide');
    final itemsMid = tester.getTopLeft(find.text('كابتشينو')).dy;
    expect(itemsMid, greaterThan(itemsStart + 3), reason: 'the items line is settling downward');
    expect(tester.getTopLeft(find.text('كرّر آخر طلب')).dy, labelBefore, reason: 'the label never moves');
    expect(tester.getTopLeft(find.text('متاجري')).dy, listBefore, reason: 'the card never changes size');

    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('كابتشينو')).dy - itemsStart, closeTo(14, 1), reason: 'it settled 14 pt, into its place');
    expect(tester.getTopLeft(find.text('متاجري')).dy, listBefore);
    expect(find.ancestor(of: find.text('استروف'), matching: find.byType(Opacity)), findsNothing,
        reason: 'landed: no opacity layer left behind');
  });

  testWidgets('a guest never sees the card, not even its frame', (tester) async {
    await pumpHome(tester, container(signedIn: false));
    await tester.pumpAndSettle();
    expect(find.text('كرّر آخر طلب'), findsNothing);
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

  testWidgets('the entrance does not wait for the reorder card', (tester) async {
    // The reorder query lands well after the stores (sign-in check, then two
    // order lists from a far server). Holding the list for it read as a
    // delay the moment it shipped, so the list rises on its own data.
    final reorder = Completer<OrderResult?>();
    await pumpHome(tester, container(reorder: reorder.future));
    await tester.pump(); // the stores land
    await tester.pump(); // the controller starts

    final start = tester.getTopLeft(find.text(storeName)).dy;
    await tester.pump(const Duration(milliseconds: 150));
    expect(tester.getTopLeft(find.text(storeName)).dy, lessThan(start), reason: 'rising while the reorder query is still pending');

    await tester.pumpAndSettle();
    reorder.complete(null);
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
