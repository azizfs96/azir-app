import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wasla/core/localization/strings.dart';
import 'package:wasla/core/location/location_onboarding.dart';
import 'package:wasla/core/location/saved_location.dart';

/// Automatic location on launch: the decision (confirm / update / stay quiet),
/// the device-side persistence, and the sheet that asks the customer.
void main() {
  const riyadhCentre = (24.7136, 46.6753);
  const riyadhNorth = (24.8300, 46.6500); // ~13 km away
  const nextDoor = (24.7140, 46.6760); // ~80 m away

  SavedLocation saved((double, double) p) => SavedLocation(
        latitude: p.$1, longitude: p.$2, addressText: 'حي الملقا، الرياض', confirmedAt: DateTime(2026, 1, 1));
  DetectedLocation detected((double, double) p) => DetectedLocation(latitude: p.$1, longitude: p.$2);

  group('decision', () {
    final now = DateTime(2026, 11, 30, 12);

    test('no fix → nothing; nothing saved → confirm', () {
      expect(decideLaunchLocation(saved: null, detected: null, lastPrompt: null, now: now), LaunchLocationKind.none);
      expect(decideLaunchLocation(saved: null, detected: detected(riyadhCentre), lastPrompt: null, now: now), LaunchLocationKind.confirmNew);
    });

    test('still near the saved location → nothing', () {
      expect(decideLaunchLocation(saved: saved(riyadhCentre), detected: detected(nextDoor), lastPrompt: null, now: now), LaunchLocationKind.none);
    });

    test('moved far → suggest an update, but not twice for the same spot within the gap', () {
      expect(decideLaunchLocation(saved: saved(riyadhCentre), detected: detected(riyadhNorth), lastPrompt: null, now: now), LaunchLocationKind.suggestUpdate);

      final askedHere = LocationPromptMemo(latitude: riyadhNorth.$1, longitude: riyadhNorth.$2, at: now.subtract(const Duration(hours: 1)));
      expect(decideLaunchLocation(saved: saved(riyadhCentre), detected: detected(riyadhNorth), lastPrompt: askedHere, now: now), LaunchLocationKind.none);

      final askedLongAgo = LocationPromptMemo(latitude: riyadhNorth.$1, longitude: riyadhNorth.$2, at: now.subtract(const Duration(hours: 9)));
      expect(decideLaunchLocation(saved: saved(riyadhCentre), detected: detected(riyadhNorth), lastPrompt: askedLongAgo, now: now), LaunchLocationKind.suggestUpdate);

      final askedElsewhere = LocationPromptMemo(latitude: 24.60, longitude: 46.70, at: now.subtract(const Duration(minutes: 5)));
      expect(decideLaunchLocation(saved: saved(riyadhCentre), detected: detected(riyadhNorth), lastPrompt: askedElsewhere, now: now), LaunchLocationKind.suggestUpdate);
    });
  });

  group('persistence', () {
    test('a saved location survives a round trip through preferences', () async {
      SharedPreferences.setMockInitialValues({});
      const store = SavedLocationStore();
      expect(await store.read(), isNull);

      await store.write(saved(riyadhCentre).copyWith(serverAddressId: 7));
      final back = await store.read();
      expect(back?.latitude, riyadhCentre.$1);
      expect(back?.addressText, 'حي الملقا، الرياض');
      expect(back?.serverAddressId, 7);

      await store.write(null);
      expect(await store.read(), isNull);
    });
  });

  group('launch sheet', () {
    Future<ProviderContainer> pump(WidgetTester tester, {SavedLocation? already, required (double, double)? fix}) async {
      SharedPreferences.setMockInitialValues({});
      if (already != null) await const SavedLocationStore().write(already);
      LaunchLocationGate.ranThisSession = false;
      tester.view.physicalSize = const Size(1170, 2532);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);

      final container = ProviderContainer(overrides: [
        locationOnboardingProvider.overrideWith(
          (ref) => LocationOnboarding(ref, positions: _FakePositions(fix), geocode: (_, _) async => 'حي النرجس، شارع الأمير سعود، الرياض'),
        ),
      ]);
      addTearDown(container.dispose);
      final router = GoRouter(routes: [
        GoRoute(path: '/', builder: (_, _) => const Scaffold(body: Column(children: [LaunchLocationGate(), Text('HOME')]))),
        GoRoute(path: '/location/pick', builder: (_, _) => const Scaffold(body: Text('PICKER'))),
      ]);
      await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          routerConfig: router,
          locale: const Locale('ar'),
          supportedLocales: Strings.supported,
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
        ),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpAndSettle();
      return container;
    }

    testWidgets('first launch: the detected address is shown and confirming saves it as the default', (tester) async {
      final c = await pump(tester, fix: riyadhCentre);

      expect(find.text('هل هذا موقعك؟'), findsOneWidget);
      expect(find.text('حي النرجس، شارع الأمير سعود، الرياض'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('launch-location-confirm')));
      await tester.pumpAndSettle();

      final saved = await c.read(savedLocationProvider.future);
      expect(saved?.addressText, 'حي النرجس، شارع الأمير سعود، الرياض');
      expect(saved?.latitude, riyadhCentre.$1);
      expect(find.text('هل هذا موقعك؟'), findsNothing);
      expect(await const SavedLocationStore().read(), isNotNull, reason: 'persisted on the device');
    });

    testWidgets('"change" opens the guest-safe map picker', (tester) async {
      await pump(tester, fix: riyadhCentre);
      await tester.tap(find.byKey(const ValueKey('launch-location-change')));
      await tester.pumpAndSettle();
      expect(find.text('PICKER'), findsOneWidget);
    });

    testWidgets('no GPS fix: nothing is asked and nothing is forced', (tester) async {
      await pump(tester, fix: null);
      expect(find.text('هل هذا موقعك؟'), findsNothing);
      expect(find.text('HOME'), findsOneWidget);
    });

    testWidgets('later launch near the saved spot stays quiet; far away asks to update and can keep', (tester) async {
      await pump(tester, already: saved(riyadhCentre), fix: nextDoor);
      expect(find.text('يبدو أنك في موقع مختلف'), findsNothing);

      final c = await pump(tester, already: saved(riyadhCentre), fix: riyadhNorth);
      expect(find.text('يبدو أنك في موقع مختلف'), findsOneWidget);
      expect(find.text('حي الملقا، الرياض'), findsOneWidget, reason: 'the saved location is shown for comparison');

      await tester.tap(find.byKey(const ValueKey('launch-location-keep')));
      await tester.pumpAndSettle();
      final still = await c.read(savedLocationProvider.future);
      expect(still?.addressText, 'حي الملقا، الرياض');
    });

    testWidgets('far away + update replaces the saved location', (tester) async {
      final c = await pump(tester, already: saved(riyadhCentre), fix: riyadhNorth);
      await tester.tap(find.byKey(const ValueKey('launch-location-confirm')));
      await tester.pumpAndSettle();
      final now = await c.read(savedLocationProvider.future);
      expect(now?.latitude, riyadhNorth.$1);
      expect(now?.addressText, 'حي النرجس، شارع الأمير سعود، الرياض');
    });
  });
}

class _FakePositions implements PositionSource {
  const _FakePositions(this.fix);

  final (double, double)? fix;

  @override
  Future<(double, double)?> current({required bool mayRequestPermission}) async => fix;
}
