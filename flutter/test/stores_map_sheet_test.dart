import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wasla/core/localization/strings.dart';
import 'package:wasla/core/location/saved_location.dart';
import 'package:wasla/features/stores/data/nearby_stores.dart';
import 'package:wasla/features/stores/presentation/stores_map_screen.dart';

/// The stores map's details panel: it must rise from below the bottom edge of
/// the screen and give way to the bottom bar, not appear in place.
void main() {
  const name = 'سوق الملقا';

  NearbyStore store(String token, String storeName, {bool open = true}) => NearbyStore(
        token: token,
        name: storeName,
        type: 'supermarket',
        latitude: 24.81,
        longitude: 46.61,
        distanceKm: 1.2,
        isOpen: open,
        closesAt: open ? '2:00 ص' : null,
        prepMinutes: 25,
        deliveryFee: 7,
        minOrder: 30,
      );

  Future<double> pump(WidgetTester tester, {List<NearbyStore>? stores}) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final container = ProviderContainer(overrides: [
      savedLocationStoreProvider.overrideWithValue(const _FixedLocation()),
      nearbyStoresProvider.overrideWith((ref, query) async => stores ?? [store('MKT', name)]),
    ]);
    addTearDown(container.dispose);

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        locale: const Locale('ar'),
        supportedLocales: Strings.supported,
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: const StoresMapScreen(),
      ),
    ));
    await tester.pumpAndSettle();
    return tester.view.physicalSize.height / tester.view.devicePixelRatio;
  }

  /// Selects the first store the way a customer can without a live map: the
  /// list view, whose rows select the store and return to the map.
  Future<void> selectFirstStore(WidgetTester tester) async {
    await tester.tap(find.text('عرض كقائمة'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(name).first);
    await tester.pump(); // the first frame of the panel's motion
  }

  testWidgets('the details panel starts below the bottom edge and rises into place', (tester) async {
    final screenHeight = await pump(tester);
    expect(find.text('عرض كقائمة'), findsOneWidget, reason: 'the bottom bar is there first');

    await selectFirstStore(tester);

    // Frame one: the whole panel is still off-screen.
    final start = tester.getTopLeft(find.text(name)).dy;
    expect(start, greaterThanOrEqualTo(screenHeight), reason: 'the panel begins below the screen');

    // It climbs, frame after frame, rather than jumping into place.
    await tester.pump(const Duration(milliseconds: 90));
    final early = tester.getTopLeft(find.text(name)).dy;
    await tester.pump(const Duration(milliseconds: 120));
    final later = tester.getTopLeft(find.text(name)).dy;
    expect(early, lessThan(start));
    expect(later, lessThan(early));
    expect(later, greaterThan(0));

    await tester.pumpAndSettle();
    final settled = tester.getTopLeft(find.text(name)).dy;
    expect(settled, lessThan(later), reason: 'it keeps rising to its resting place');
    expect(settled, lessThan(screenHeight - 100), reason: 'the panel is on screen');
    // The map is still behind it: the panel does not fill the screen.
    expect(settled, greaterThan(screenHeight / 2));
    // Its content arrived with it.
    expect(find.text('الأكثر طلبًا'), findsNothing, reason: 'this store has no picks');
    expect(find.text('دخول المتجر'), findsOneWidget);
    expect(find.textContaining('مفتوح حتى'), findsOneWidget);
  });

  testWidgets('the panel replaces the bottom bar outright and restores it on dismissal', (tester) async {
    await pump(tester);
    final barBefore = tester.getTopLeft(find.text('عرض كقائمة')).dy;

    await selectFirstStore(tester);
    await tester.pumpAndSettle();
    expect(find.text('عرض كقائمة'), findsNothing, reason: 'the bar is replaced, not slid away alongside');

    // Dismiss: the panel goes back down and the bar comes back where it was.
    await tester.tap(find.byIcon(Icons.close_rounded));
    await tester.pumpAndSettle();
    expect(find.text(name), findsNothing, reason: 'the panel is gone once it has closed');
    expect(tester.getTopLeft(find.text('عرض كقائمة')).dy, barBefore);
  });

  testWidgets('the card arrives at its full height and only the picks glide in', (tester) async {
    await pump(tester, stores: [
      NearbyStore(
        token: 'MKT',
        name: name,
        type: 'supermarket',
        latitude: 24.81,
        longitude: 46.61,
        distanceKm: 1.2,
        isOpen: true,
        prepMinutes: 25,
        featured: const [
          NearbyProduct(id: 7, name: 'حليب', price: 8.5),
          NearbyProduct(id: 8, name: 'خبز', price: 3.25),
          NearbyProduct(id: 9, name: 'بيض', price: 12),
          NearbyProduct(id: 10, name: 'أرز', price: 25),
          NearbyProduct(id: 11, name: 'زيت', price: 31.75),
        ],
      ),
    ]);
    await selectFirstStore(tester);

    // Every part is in place from the first frame — the picks' row included,
    // so the card never resizes.
    expect(find.text('الأكثر طلبًا'), findsOneWidget, reason: 'the card arrives finished, not half built');
    expect(find.textContaining('ر.س'), findsNWidgets(5), reason: 'all five picks hold their space');

    await tester.pump(const Duration(milliseconds: 560)); // just landed
    final landed = tester.getTopLeft(find.text(name)).dy;

    // Part way through, the first pick has settled while the last is still on
    // its way: each one is its own arrival, not one burst.
    await tester.pump(const Duration(milliseconds: 280));
    final firstMid = tester.getTopLeft(find.text('8.50 ر.س')).dx;
    final lastMid = tester.getTopLeft(find.text('31.75 ر.س')).dx;

    await tester.pumpAndSettle();
    final firstEnd = tester.getTopLeft(find.text('8.50 ر.س')).dx;
    final lastEnd = tester.getTopLeft(find.text('31.75 ر.س')).dx;
    expect((firstMid - firstEnd).abs(), lessThan(3), reason: 'the first pick had all but arrived');
    expect(lastMid - lastEnd, greaterThan(4 * (firstMid - firstEnd).abs()), reason: 'the last was still well behind it');

    expect(tester.getTopLeft(find.text(name)).dy, landed, reason: 'the card held its height throughout');
  });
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
