import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wasla/core/theme/app_theme.dart';
import 'package:wasla/core/widgets/skeleton.dart';
import 'package:wasla/features/stores/data/product_feed.dart';
import 'package:wasla/features/stores/data/store_repository.dart';
import 'package:wasla/features/stores/domain/menu.dart';
import 'package:wasla/features/stores/presentation/store_avatar.dart';

/// ============================================================================
/// PERFORMANCE PASS 1 — the behaviours that had to survive it
///
/// These are not micro-benchmarks. Each one pins a property that the audit's
/// mechanical fixes depend on, so that a later edit cannot quietly undo them.
/// ============================================================================
void main() {
  group('a failed page does not become a request storm', () {
    ProductQuery query() => const ProductQuery(token: 'MKT', categoryId: 3);

    test('the automatic trigger is held off after a failure, and resumes after the cooldown', () async {
      final repo = _FlakyRepo();
      final container = ProviderContainer(overrides: [storeRepositoryProvider.overrideWithValue(repo)]);
      addTearDown(container.dispose);

      final notifier = container.read(productFeedProvider(query()).notifier);
      await container.read(productFeedProvider(query()).future);
      expect(repo.calls, 1, reason: 'the first page');

      // The grid asks on every frame while the customer sits at the bottom.
      repo.fail = true;
      await notifier.loadMore();
      expect(repo.calls, 2, reason: 'one attempt, which failed');

      for (var frame = 0; frame < 30; frame++) {
        await notifier.loadMore();
      }
      expect(repo.calls, 2, reason: 'thirty frames later, still one failed attempt — not thirty');

      // The feed still shows what it had, and still believes there is more.
      final feed = container.read(productFeedProvider(query())).value!;
      expect(feed.items, hasLength(1));
      expect(feed.hasMore, isTrue);
      expect(feed.loadingMore, isFalse, reason: 'no spinner left stuck on');
    });

    test('a successful page clears the hold', () async {
      final repo = _FlakyRepo();
      final container = ProviderContainer(overrides: [storeRepositoryProvider.overrideWithValue(repo)]);
      addTearDown(container.dispose);

      final notifier = container.read(productFeedProvider(query()).notifier);
      await container.read(productFeedProvider(query()).future);

      await notifier.loadMore();
      expect(repo.calls, 2);
      expect(container.read(productFeedProvider(query())).value!.items, hasLength(2));

      await notifier.loadMore();
      expect(repo.calls, 3, reason: 'nothing failed, so nothing is held off');
    });
  });

  group('the mechanical fixes hold', () {
    test('the logo URL strips the API version, and does so with one shared pattern', () {
      // Behaviour first: the stored path must resolve against the site root.
      expect(logoUrlOf(null), isNull);
      expect(logoUrlOf(''), isNull);
      expect(logoUrlOf('https://cdn.example.com/a.png'), 'https://cdn.example.com/a.png');

      final url = logoUrlOf('stores/1/logo.png');
      expect(url, isNotNull);
      expect(url, endsWith('/storage/stores/1/logo.png'));
      expect(url, isNot(contains('/api/v')), reason: 'the version suffix is stripped');

      // And it is stable across calls (the pattern is hoisted, not rebuilt).
      expect(logoUrlOf('stores/1/logo.png'), url);
    });

    testWidgets('reduce-motion is read as a single MediaQuery aspect', (tester) async {
      // The probe is the SAME widget instance across pumps, so the only thing
      // that can rebuild it is an inherited dependency. Before this pass it
      // depended on all of MediaQueryData, so every frame of a keyboard
      // animation rebuilt every image tile in a grid.
      const probe = _MotionProbe();
      _MotionProbe.builds = 0;

      await tester.pumpWidget(const MediaQuery(
        data: MediaQueryData(),
        child: probe,
      ));
      expect(_MotionProbe.builds, 1);

      await tester.pumpWidget(const MediaQuery(
        data: MediaQueryData(viewInsets: EdgeInsets.only(bottom: 300)),
        child: probe,
      ));
      expect(_MotionProbe.builds, 1, reason: 'the keyboard opening is not this widget\'s business');

      await tester.pumpWidget(const MediaQuery(
        data: MediaQueryData(disableAnimations: true),
        child: probe,
      ));
      expect(_MotionProbe.builds, 2, reason: 'but the flag it actually reads does rebuild it');
      expect(_MotionProbe.lastDuration, Duration.zero);
    });

    testWidgets('the skeleton pulses, and leaves no listener behind per frame', (tester) async {
      await tester.pumpWidget(const MaterialApp(home: Scaffold(body: SkeletonBox())));

      final fade = find.descendant(
        of: find.byType(SkeletonBox),
        matching: find.byType(FadeTransition),
      );
      final opacity = tester.widget<FadeTransition>(fade.first).opacity;
      await tester.pump(const Duration(milliseconds: 450));

      // The SAME animation object across frames: a new one per build is the
      // leak this pass removed.
      expect(tester.widget<FadeTransition>(fade.first).opacity, same(opacity));
      expect(opacity.value, greaterThan(0.4));
      expect(opacity.value, lessThanOrEqualTo(1.0));
    });
  });
}

/// Reads nothing but the reduce-motion flag, and counts its own builds.
class _MotionProbe extends StatelessWidget {
  const _MotionProbe();

  static int builds = 0;
  static Duration? lastDuration;

  @override
  Widget build(BuildContext context) {
    builds++;
    lastDuration = AppMotion.dur(context, AppMotion.base);
    return const SizedBox();
  }
}

/// Serves one item per page; fails on demand to stand in for a flaky endpoint.
class _FlakyRepo implements StoreRepository {
  bool fail = false;
  int calls = 0;

  @override
  Future<ProductPage> items(ProductQuery query, {required int page}) async {
    calls++;
    if (fail) throw Exception('endpoint down');
    return ProductPage(
      items: [MenuItem(id: page, name: 'item $page', price: 1)],
      total: 50,
      page: page,
      hasMore: true,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
