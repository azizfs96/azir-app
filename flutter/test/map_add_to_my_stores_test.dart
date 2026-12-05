import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wasla/core/localization/strings.dart';
import 'package:wasla/core/router/app_router.dart';
import 'package:wasla/core/location/saved_location.dart';
import 'package:wasla/core/network/api_client.dart';
import 'package:wasla/core/storage/token_store.dart';
import 'package:wasla/features/home/data/my_stores_repository.dart';
import 'package:wasla/features/stores/data/nearby_stores.dart';
import 'package:wasla/features/stores/data/store_repository.dart';
import 'package:wasla/features/stores/domain/storefront.dart';
import 'package:wasla/features/stores/presentation/storefront_screen.dart';
import 'package:wasla/features/stores/presentation/stores_map_screen.dart';

/// ============================================================================
/// A STORE SEEN ON THE MAP IS NOT A STORE THE CUSTOMER HAS
///
/// The owner's rule (2026-12-05): browsing in from the map must never add a
/// store to the home list. It is added when the customer taps the card's own
/// button, or when they place an order (which the server does on its side).
/// ============================================================================
void main() {
  const name = 'سوق الملقا';

  NearbyStore store() => const NearbyStore(
        token: 'MKT',
        name: name,
        type: 'supermarket',
        latitude: 24.81,
        longitude: 46.61,
        distanceKm: 1.2,
        isOpen: true,
        prepMinutes: 25,
      );

  Widget app(Widget home, ProviderContainer container) => UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          locale: const Locale('ar'),
          supportedLocales: Strings.supported,
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: home,
        ),
      );

  /// Opens the map and selects the store through the list view, which is the
  /// one path that works without a live Mapbox view.
  Future<void> openCard(WidgetTester tester, _FakeMyStores fake) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final container = ProviderContainer(overrides: [
      savedLocationStoreProvider.overrideWithValue(const _FixedLocation()),
      nearbyStoresProvider.overrideWith((ref, query) async => [store()]),
      myStoresRepositoryProvider.overrideWithValue(fake),
      myStoresProvider.overrideWith((ref) async => fake.list()),
    ]);
    addTearDown(container.dispose);

    await tester.pumpWidget(app(const StoresMapScreen(), container));
    await tester.pumpAndSettle();
    await tester.tap(find.text('عرض كقائمة'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(name).first);
    await tester.pumpAndSettle();
  }

  Finder addButton() => find.byIcon(Icons.bookmark_add_outlined);
  Finder savedButton() => find.byIcon(Icons.bookmark_rounded);

  testWidgets('the card has an add button, and it adds the store to My Stores', (tester) async {
    final fake = _FakeMyStores();
    await openCard(tester, fake);

    expect(addButton(), findsOneWidget, reason: 'the card offers the store, it does not take it');
    expect(savedButton(), findsNothing);
    expect(fake.added, isEmpty, reason: 'nothing was added by looking at the card');

    await tester.tap(addButton());
    await tester.pumpAndSettle();

    expect(fake.added, [('MKT', 'map')], reason: 'added once, and recorded as coming from the map');
    expect(find.textContaining('تمت إضافة'), findsOneWidget, reason: 'the customer is told');
    expect(savedButton(), findsOneWidget, reason: 'the button now shows the store is in the list');
    expect(addButton(), findsNothing);
  });

  testWidgets('an already-added store cannot be added twice', (tester) async {
    final fake = _FakeMyStores(initial: const ['MKT']);
    await openCard(tester, fake);

    expect(savedButton(), findsOneWidget);
    await tester.tap(savedButton());
    await tester.pumpAndSettle();
    expect(fake.added, isEmpty);
  });

  testWidgets('entering a store from the map does not add it; a scan still does', (tester) async {
    // The screen is left loading on purpose: this is about what opening it
    // does to My Stores, not about what it paints — but the skeleton still
    // needs a phone-shaped viewport to lay out in.
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    for (final (remember, expected) in [(false, <(String, String)>[]), (true, [('MKT', 'qr')])]) {
      final fake = _FakeMyStores();
      final container = ProviderContainer(overrides: [
        myStoresRepositoryProvider.overrideWithValue(fake),
        storefrontProvider.overrideWith((ref, token) => Completer<Storefront>().future),
      ]);
      addTearDown(container.dispose);

      // A distinct key per pass: without one Flutter reuses the live State
      // and initState — the thing under test — never runs again.
      await tester.pumpWidget(app(
        StorefrontScreen(key: ValueKey(remember), token: 'MKT', remember: remember),
        container,
      ));
      await tester.pump();
      await tester.pump();

      expect(fake.added, expected, reason: 'remember: $remember');
    }
  });

  testWidgets('a storefront entered from the map rises from the bottom, not the side', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final container = ProviderContainer(overrides: [
      myStoresRepositoryProvider.overrideWithValue(_FakeMyStores()),
      storefrontProvider.overrideWith((ref, token) => Completer<Storefront>().future),
    ]);
    addTearDown(container.dispose);
    final router = container.read(appRouterProvider);

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        locale: const Locale('ar'),
        supportedLocales: Strings.supported,
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        routerConfig: router,
      ),
    ));
    await tester.pump();

    /// Where the arriving storefront sits part way through its transition,
    /// relative to where it comes to rest. No `pumpAndSettle` anywhere here:
    /// the home screen's skeleton shimmers forever and would time it out.
    Future<Offset> travel(String location) async {
      router.push(location);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      final moving = tester.getTopLeft(find.byType(StorefrontScreen).last);
      await tester.pump(const Duration(milliseconds: 600));
      final settled = tester.getTopLeft(find.byType(StorefrontScreen).last);
      router.pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      return moving - settled;
    }

    final fromMap = await travel('/s/MKT?from=map');
    expect(fromMap.dy, greaterThan(100), reason: 'it is still on its way up from the bottom edge');
    expect(fromMap.dx, moreOrLessEquals(0, epsilon: 1), reason: 'and it does not come from the side');

    // The control: an ordinary entry keeps the platform's own push, whatever
    // it is on this platform — the point is that it does NOT rise.
    final pushed = await travel('/s/MKT');
    expect(pushed.dy.abs(), lessThan(fromMap.dy / 4), reason: 'no bottom-up travel on an ordinary push');
  });

  testWidgets('the map route is the one that opts out', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final container = ProviderContainer(overrides: [
      myStoresRepositoryProvider.overrideWithValue(_FakeMyStores()),
      storefrontProvider.overrideWith((ref, token) => Completer<Storefront>().future),
    ]);
    addTearDown(container.dispose);
    final router = container.read(appRouterProvider);

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        locale: const Locale('ar'),
        supportedLocales: Strings.supported,
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        routerConfig: router,
      ),
    ));
    await tester.pump();

    router.push('/s/MKT?from=map');
    await tester.pump();
    await tester.pump();
    expect(tester.widgetList<StorefrontScreen>(find.byType(StorefrontScreen)).last.remember, isFalse);

    router.push('/s/MKT');
    await tester.pump();
    await tester.pump();
    expect(tester.widgetList<StorefrontScreen>(find.byType(StorefrontScreen)).last.remember, isTrue);
  });
}

/// Records what the app asks to be added, and answers `list()` from that.
class _FakeMyStores extends MyStoresRepository {
  _FakeMyStores({List<String> initial = const []})
      : _tokens = [...initial],
        super(ApiClient(TokenStore()), TokenStore());

  final List<String> _tokens;

  /// (token, added_via) per add call.
  final List<(String, String)> added = [];

  @override
  Future<void> add(String token, {String via = 'qr'}) async {
    added.add((token, via));
    _tokens.add(token);
  }

  @override
  Future<List<MyStore>> list() async => [for (final t in _tokens) MyStore(token: t, name: t)];
}

class _FixedLocation extends SavedLocationStore {
  const _FixedLocation();

  @override
  Future<SavedLocation?> read() async => SavedLocation(
        latitude: 24.8,
        longitude: 46.6,
        addressText: 'حي الملقا',
        confirmedAt: DateTime(2026, 12, 5),
      );
}
