import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:wasla/core/localization/strings.dart';
import 'package:wasla/features/grocery/smart_list_repository.dart';
import 'package:wasla/features/grocery/smart_list_screen.dart';
import 'package:wasla/features/menu/cart_controller.dart';

/// The smart shopping list screen: the list goes to the API once, results
/// come back grouped, only exact in-stock matches start ticked, the customer
/// can tick more / change quantities / swap options, and one tap puts the
/// selection into the ordinary cart.
void main() {
  Map<String, dynamic> item(int id, String name, double price, {bool inStock = true, String? unit, String? brand}) => {
        'id': id, 'name': name, 'price': price, 'unit': unit, 'brand': brand,
        'in_stock': inStock, 'is_available': true, 'stock_quantity': inStock ? 10 : 0,
      };

  final fixture = {
    'source': 'ai',
    'cached': false,
    'notice': null,
    'summary': {'matched': 2, 'unavailable': 1, 'alternative': 0, 'unmatched': 1, 'total': 4},
    'items': [
      {
        'index': 0,
        'request': {'text': 'حليب المراعي 2 لتر', 'name': 'حليب', 'brand': 'المراعي', 'size': '2 L', 'quantity': 1, 'unit': 'piece'},
        'status': 'matched',
        'suggested_item_id': 10,
        'matches': [
          {'confidence': 'high', 'score': 0.9, 'item': item(10, 'حليب المراعي كامل الدسم', 12, unit: '2 لتر', brand: 'المراعي')},
          {'confidence': 'medium', 'score': 0.6, 'item': item(11, 'حليب المراعي قليل الدسم', 12.5, unit: '2 لتر', brand: 'المراعي')},
        ],
        'alternatives': [
          {'reason': 'brand', 'score': 0.5, 'item': item(12, 'حليب نادك', 11, unit: '2 لتر', brand: 'نادك')},
        ],
      },
      {
        'index': 1,
        'request': {'text': '3 علب تونة', 'name': 'تونة', 'quantity': 3, 'unit': 'can'},
        'status': 'matched',
        'suggested_item_id': null,
        'matches': [
          {'confidence': 'medium', 'score': 0.55, 'item': item(20, 'تونة ريو ماري', 9.25, unit: '160 جم')},
        ],
        'alternatives': const [],
      },
      {
        'index': 2,
        'request': {'text': 'شامبو', 'name': 'شامبو', 'quantity': 1},
        'status': 'unmatched',
        'suggested_item_id': null,
        'matches': const [],
        'alternatives': const [],
      },
      {
        'index': 3,
        'request': {'text': 'تونة قودي', 'name': 'تونة', 'brand': 'قودي', 'quantity': 1},
        'status': 'unavailable',
        'suggested_item_id': null,
        'matches': [
          {'confidence': 'high', 'score': 0.9, 'item': item(30, 'تونة قودي', 7.5, inStock: false)},
        ],
        'alternatives': [
          {'reason': 'brand', 'score': 0.5, 'item': item(31, 'تونة العلالي', 8, unit: '170 جم')},
        ],
      },
    ],
  };

  Future<({ProviderContainer container, List<String> sent, GoRouter router})> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final sent = <String>[];
    final container = ProviderContainer(overrides: [
      smartListRepositoryProvider.overrideWithValue(_FakeRepository(fixture, sent)),
    ]);
    addTearDown(container.dispose);
    final router = GoRouter(routes: [
      GoRoute(path: '/', builder: (_, _) => const SmartListScreen(token: 'MKT')),
      GoRoute(path: '/s/MKT/cart', builder: (_, _) => const Scaffold(body: Text('CART SCREEN'))),
    ]);
    await tester.pumpWidget(
      UncontrolledProviderScope(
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
      ),
    );
    await tester.pump();
    return (container: container, sent: sent, router: router);
  }

  Future<void> submit(WidgetTester tester, String text) async {
    await tester.enterText(find.byKey(const ValueKey('smart-list-input')), text);
    await tester.tap(find.byKey(const ValueKey('smart-list-submit')));
    await tester.pump(); // loading
    await tester.pump(const Duration(milliseconds: 50)); // results
    await tester.pump(const Duration(milliseconds: 200));
  }

  group('smart shopping list', () {
    testWidgets('an empty list never reaches the API', (tester) async {
      final h = await pump(tester);
      await tester.tap(find.byKey(const ValueKey('smart-list-submit')));
      await tester.pump();
      expect(h.sent, isEmpty);
      expect(find.text('اكتب منتجاً واحداً على الأقل.'), findsOneWidget);
    });

    testWidgets('results are grouped and only the exact in-stock match starts ticked', (tester) async {
      final h = await pump(tester);
      await submit(tester, 'حليب المراعي 2 لتر، 3 علب تونة، شامبو، تونة قودي');

      expect(h.sent, ['حليب المراعي 2 لتر، 3 علب تونة، شامبو، تونة قودي']);
      expect(find.text('منتجات مطابقة'), findsOneWidget);
      expect(find.text('غير متوفر / لم نجده'), findsOneWidget);
      expect(find.text('حليب المراعي كامل الدسم'), findsOneWidget);
      expect(find.text('لم نجد هذا المنتج في المتجر'), findsOneWidget);
      expect(find.text('المنتج المطابق نفد من المخزون'), findsOneWidget);

      // Only the milk (high, in stock) is pre-selected: 1 product, 12.00.
      expect(find.text('1 منتج محدد'), findsOneWidget);
      expect(find.text('12.00 ر.س'), findsWidgets);
    });

    testWidgets('ticking, quantities and the one-tap add go through the ordinary cart', (tester) async {
      final h = await pump(tester);
      await submit(tester, 'حليب المراعي 2 لتر، 3 علب تونة');

      // Tick the medium-confidence tuna (requested quantity 3 is kept).
      await tester.tap(find.byKey(const ValueKey('smart-check-1')));
      await tester.pump();
      expect(find.text('2 منتج محدد'), findsOneWidget);

      // Bump the milk from 1 to 2.
      await tester.tap(find.byKey(const ValueKey('smart-qty-plus')).first);
      await tester.pump();
      expect(find.text('2 منتج محدد'), findsOneWidget);

      await tester.ensureVisible(find.byKey(const ValueKey('smart-add-selected')));
      await tester.tap(find.byKey(const ValueKey('smart-add-selected')));
      await tester.pumpAndSettle();

      final cart = h.container.read(cartProvider);
      expect(cart.storeToken, 'MKT');
      final byId = {for (final l in cart.lines) l.item.id: l.quantity};
      expect(byId, {10: 2, 20: 3});
      expect(find.text('CART SCREEN'), findsOneWidget);
      // The list screen is replaced, not stacked under the cart: after checkout
      // replaces the cart with the order, "back" must not resurface it.
      expect(h.router.canPop(), isFalse);
    });

    testWidgets('select all ticks every addable product and clear unticks them', (tester) async {
      final h = await pump(tester);
      await submit(tester, 'حليب، تونة');

      await tester.tap(find.byKey(const ValueKey('smart-select-all')));
      await tester.pump();
      // Milk and tuna. The sold-out Goody is never swapped for its alternative
      // on the customer's behalf, so it is not addable until they pick one.
      expect(find.text('2 منتج محدد'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('smart-select-all')));
      await tester.pump();
      expect(find.text('0 منتج محدد'), findsOneWidget);
      expect(h.container.read(cartProvider).lines, isEmpty);
    });
  });
}

class _FakeRepository implements SmartListRepository {
  _FakeRepository(this.fixture, this.sent);

  final Map<String, dynamic> fixture;
  final List<String> sent;

  @override
  Future<SmartListResult> analyse(String storeToken, String text) async {
    sent.add(text);
    await Future<void>.delayed(const Duration(milliseconds: 10));
    return SmartListResult.fromJson(fixture);
  }
}
